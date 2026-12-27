// Copyright 2022 Google LLC
// Copyright 2026 liyun6666
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// Ported and adapted to MoonBit from google/liblc3 (src/spec.c).

///|
/// LC3 spectral entropy decoding, residual/LSB refinement, global gain
/// unquantization, and comfort noise filling.

///|
priv struct SpecSide {
  nq : Int32
  lsb_mode : Bool
  g_idx : Int32
}

///|
priv struct SpecAnalysis {
  mut nbits_off : Double
  mut nbits_spare : Int32
  e_q16 : FixedArray[Int32]
}

///|
fn SpecAnalysis::new() -> SpecAnalysis {
  { nbits_off: 0.0, nbits_spare: 0, e_q16: FixedArray::make(100, 0), }
}

///|
fn spec_db_q16(x : Double) -> Int32 {
  let v = if x > 1.0e-10 { x } else { 1.0e-10 }
  // 10 * log10(v) in Q16: 10 / ln(10) * 65536 = 284619.24...
  (4.34294481903251827651 * @math.ln(v) * 65536.0).to_int()
}

///|
fn spec_estimate_gain(
  dt : FrameDuration,
  sr : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  nbits_budget : Int32,
  nbits_off : Double,
  g_off : Int32,
  e_q16 : FixedArray[Int32],
) -> (Int32, Int32, Bool) {
  let n4 = encoded_bins(dt, sr) / 4
  let mut x2_max = 0.0
  for i = 0; i < n4; i = i + 1 {
    let base = x_off + 4 * i
    let x0 = x[base] * x[base]
    let x1 = x[base + 1] * x[base + 1]
    let x2 = x[base + 2] * x[base + 2]
    let x3 = x[base + 3] * x[base + 3]
    if x0 > x2_max {
      x2_max = x0
    }
    if x1 > x2_max {
      x2_max = x1
    }
    if x2 > x2_max {
      x2_max = x2
    }
    if x3 > x2_max {
      x2_max = x3
    }
    e_q16[i] = spec_db_q16(x0 + x1 + x2 + x3)
  }
  let x_max = x2_max.sqrt()
  let nbits = (nbits_budget.to_double() + nbits_off + 0.5).to_int()
  let mut g_int = 255 - g_off
  let k_20_28 = 46811
  let k_2u7 = 176947L
  let k_1u4 = 91750L
  let target = nbits.to_int64() * k_1u4
  let mut j0 = n4 - 1
  let mut step = 128
  while step > 0 {
    let gn = (g_int - step) * k_20_28
    let mut j = j0
    while j >= 0 && e_q16[j] < gn {
      j -= 1
    }
    let j1 = j
    let mut v = 0L
    while j >= 0 {
      let e_diff = e_q16[j] - gn
      if e_diff < 0 {
        v += k_2u7
      } else if e_diff < 43 << 16 {
        v += (e_diff + (7 << 16)).to_int64()
      } else {
        v += (2 * e_diff - (36 << 16)).to_int64()
      }
      j -= 1
    }
    if v > target {
      j0 = j1
    } else {
      g_int = g_int - step
    }
    step = step >> 1
  }
  let x_lim = 32767.0
  let mut g_min = 255 - g_off
  step = 128
  while step > 0 {
    if x_lim * unquantize_gain(g_min - step) > x_max {
      g_min -= step
    }
    step = step >> 1
  }
  let reset_off = g_int < g_min || x_max == 0.0
  if reset_off {
    g_int = g_min
  }
  (g_int, g_min, reset_off)
}

///|
fn spec_adjust_gain(
  sr : SampleRate,
  g_idx : Int32,
  nbits : Int32,
  nbits_budget : Int32,
  g_idx_min : Int32,
) -> Int32 {
  let (t0, t1, t2) = match sr {
    Sr8k => (80, 500, 850)
    Sr16k => (230, 1025, 1700)
    Sr24k => (380, 1550, 2550)
    Sr32k => (530, 2075, 3400)
    Sr48k => (680, 2600, 4250)
  }
  let mut den = 48
  let num = if nbits < t0 {
    3 * (nbits + 48)
  } else if nbits < t1 {
    let n0 = 3 * (t0 + 48)
    let range = t1 - t0
    den = 48 * range
    n0 * range + (nbits - t0) * (t1 - n0)
  } else if nbits < t2 {
    nbits
  } else {
    t2
  }
  let delta = (num + den / 2) / den
  if nbits < nbits_budget - (delta + 2) {
    if g_idx > g_idx_min {
      -1
    } else {
      0
    }
  } else if nbits > nbits_budget {
    let inc1 = if g_idx < 255 { 1 } else { 0 }
    let inc2 = if g_idx < 254 && nbits >= nbits_budget + delta { 1 } else { 0 }
    inc1 + inc2
  } else {
    0
  }
}

///|
fn spec_quantize(
  dt : FrameDuration,
  sr : SampleRate,
  g_int : Int32,
  x : FixedArray[Double],
  x_off : Int32,
) -> Int32 {
  let g_inv = unquantize_gain(-g_int)
  let ne = encoded_bins(dt, sr)
  let xq_min = 10.0 / 16.0
  let mut n = ne
  let mut i = 0
  while i < ne {
    let v0 = x[x_off + i] * g_inv
    let v1 = x[x_off + i + 1] * g_inv
    x[x_off + i] = v0
    x[x_off + i + 1] = v1
    if v0.abs() >= xq_min || v1.abs() >= xq_min {
      n = ne
    } else {
      n -= 2
    }
    i += 2
  }
  n
}

///|
fn spec_resolve_lsb_allowed(sr : SampleRate, nbytes : Int32) -> Bool {
  nbytes >= 20 * (3 + sr.index())
}

///|
fn spec_compute_nbits(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  n_in : Int32,
  nbits_budget_in : Int32,
) -> (Int32, Int32, Bool) {
  let high_rate = if resolve_high_rate(sr, nbytes) { 1 } else { 0 }
  let lsb_allowed = spec_resolve_lsb_allowed(sr, nbytes)
  let lsb_shift = if lsb_allowed { 1 } else { 0 }
  let ne = encoded_bins(dt, sr)
  let xq_off = 6.0 / 16.0
  let mut nbits = 0
  let mut nbits_lsb = 0
  let mut state = 0
  let mut nbits_end = 0
  let mut n_end = 0
  let budget_2048 = if nbits_budget_in > 0 {
    nbits_budget_in * 2048
  } else {
    0x7FFFFFFF
  }
  let mut i = 0
  for h = 0; h < 2; h = h + 1 {
    let half_lim = (ne + 2) >> (1 - h)
    let limit = if n_in < half_lim { n_in } else { half_lim }
    while i < limit && nbits <= budget_2048 {
      let mut a = (x[x_off + i].abs() + xq_off).to_int()
      let mut b = (x[x_off + i + 1].abs() + xq_off).to_int()
      let lut_base = ((high_rate * 2 + h) * 256 + state) * 4
      let s = (if a != 0 { 1 } else { 0 }) + (if b != 0 { 1 } else { 0 })
      nbits += s * 2048
      let mut m = (a | b) >> 2
      let mut k = 0
      if m != 0 {
        if lsb_allowed {
          let sym_idx = spectrum_lookup[lut_base + k]
          nbits += spectrum_bits[sym_idx * 17 + 16] - 4096
          k += 1
          nbits_lsb += 2 +
            (if a == 1 { 1 } else { 0 }) +
            (if b == 1 { 1 } else { 0 })
        }
        m = m >> lsb_shift
        while m != 0 {
          let kk = if k < 3 { k } else { 3 }
          let sym_idx = spectrum_lookup[lut_base + kk]
          nbits += spectrum_bits[sym_idx * 17 + 16]
          m = m >> 1
          k += 1
        }
        nbits += k * 4096
        a = a >> k
        b = b >> k
        if k > 3 {
          k = 3
        }
      }
      let msb_model = spectrum_lookup[lut_base + k]
      nbits += spectrum_bits[msb_model * 17 + a + 4 * b]
      if s != 0 && nbits <= budget_2048 {
        n_end = i + 2
        nbits_end = nbits
      }
      let state_add = if k > 1 { 12 + k } else { 1 + (a + b) * (k + 1) }
      state = ((state << 4) + state_add) & 0xFF
      i += 2
    }
  }
  let use_lsb = lsb_allowed && nbits_end + nbits_lsb * 2048 > budget_2048
  if nbits_budget_in <= 0 {
    nbits_end += nbits_lsb * 2048
  }
  ((nbits_end + 2047) / 2048, n_end, use_lsb)
}

///|
fn spec_put_quantized(
  bits : BitWriter,
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  nq : Int32,
  lsb_mode : Bool,
) -> Unit {
  let high_rate = if resolve_high_rate(sr, nbytes) { 1 } else { 0 }
  let lsb_shift = if lsb_mode { 1 } else { 0 }
  let ne = encoded_bins(dt, sr)
  let xq_off = 6.0 / 16.0
  let mut state = 0
  let mut i = 0
  for h = 0; h < 2; h = h + 1 {
    let half_lim = (ne + 2) >> (1 - h)
    let limit = if nq < half_lim { nq } else { half_lim }
    while i < limit {
      let x0 = x[x_off + i]
      let x1 = x[x_off + i + 1]
      let mut a = (x0.abs() + xq_off).to_int()
      let mut b = (x1.abs() + xq_off).to_int()
      let lut_base = ((high_rate * 2 + h) * 256 + state) * 4
      let mut m = (a | b) >> 2
      let mut k = 0
      let mut shr = 0
      if m != 0 {
        if lsb_mode {
          bits.put_symbol(
            spectrum_models_low,
            spectrum_models_range,
            spectrum_lookup[lut_base + k],
            16,
          )
          k += 1
        }
        m = m >> lsb_shift
        while m != 0 {
          bits.put_bit((a >> k) & 1)
          bits.put_bit((b >> k) & 1)
          let kk = if k < 3 { k } else { 3 }
          bits.put_symbol(
            spectrum_models_low,
            spectrum_models_range,
            spectrum_lookup[lut_base + kk],
            16,
          )
          m = m >> 1
          k += 1
        }
        a = a >> lsb_shift
        b = b >> lsb_shift
        shr = k - lsb_shift
        if k > 3 {
          k = 3
        }
      }
      if a != 0 {
        bits.put_bit(if x0 < 0.0 { 1 } else { 0 })
      }
      if b != 0 {
        bits.put_bit(if x1 < 0.0 { 1 } else { 0 })
      }
      a = a >> shr
      b = b >> shr
      bits.put_symbol(
        spectrum_models_low,
        spectrum_models_range,
        spectrum_lookup[lut_base + k],
        a + 4 * b,
      )
      let state_add = if k > 1 { 12 + k } else { 1 + (a + b) * (k + 1) }
      state = ((state << 4) + state_add) & 0xFF
      i += 2
    }
  }
}

///|
fn spec_put_residual(
  bits : BitWriter,
  nbits_in : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  n : Int32,
) -> Unit {
  let xq_lim = 10.0 / 16.0
  let mut nbits = nbits_in
  let mut i = 0
  while i < n && nbits > 0 {
    let xi = x[x_off + i]
    let xr = xi.abs()
    if xr >= xq_lim {
      let frac = xr - xr.floor()
      let b = (frac < xq_lim) != (xi < 0.0)
      bits.put_bit(if b { 1 } else { 0 })
      nbits -= 1
    }
    i += 1
  }
}

///|
fn spec_put_lsb(
  bits : BitWriter,
  nbits_in : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  n : Int32,
) -> Unit {
  let xq_off = 6.0 / 16.0
  let mut nbits = nbits_in
  let mut i = 0
  while i < n && nbits > 0 {
    let x0 = x[x_off + i]
    let x1 = x[x_off + i + 1]
    let a = (x0.abs() + xq_off).to_int()
    let b = (x1.abs() + xq_off).to_int()
    if (a | b) >> 2 != 0 {
      if nbits > 0 {
        bits.put_bit(a & 1)
        nbits -= 1
      }
      if a == 1 && nbits > 0 {
        bits.put_bit(if x0 < 0.0 { 1 } else { 0 })
        nbits -= 1
      }
      if nbits > 0 {
        bits.put_bit(b & 1)
        nbits -= 1
      }
      if b == 1 && nbits > 0 {
        bits.put_bit(if x1 < 0.0 { 1 } else { 0 })
        nbits -= 1
      }
    }
    i += 2
  }
}

///|
fn spec_estimate_noise(
  dt : FrameDuration,
  bw : Bandwidth,
  x : FixedArray[Double],
  x_off : Int32,
  n : Int32,
) -> Int32 {
  let bw_stop = encoded_bins(dt, bw.to_srate())
  let d = dt.index()
  let w = 1 + (if d >= 2 { 1 } else { 0 }) + (if d >= 3 { 1 } else { 0 })
  let xq_lim = 10.0 / 16.0
  let mut sum = 0.0
  let mut ns = 0
  let mut z = 0
  let mut i = 6 * (1 + d) - w
  let lim1 = if n < bw_stop { n } else { bw_stop }
  while i < lim1 {
    z = if x[x_off + i].abs() < xq_lim { z + 1 } else { 0 }
    if z > 2 * w {
      sum += x[x_off + i - w].abs()
      ns += 1
    }
    i += 1
  }
  while i < bw_stop + w {
    z += 1
    if z > 2 * w {
      sum += x[x_off + i - w].abs()
      ns += 1
    }
    i += 1
  }
  let nf = if ns > 0 {
    8 - (16.0 * sum / ns.to_double() + 0.5).to_int()
  } else {
    8
  }
  clip_int(nf, 0, 7)
}

///|
fn spec_get_nbits_ac(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
) -> Int32 {
  let extra = (nbytes - 1) / 160
  let extra_c = if extra < 2 { extra } else { 2 }
  get_nbits_nq(dt, sr) + 3 + extra_c
}

///|
fn spec_analyze(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  pitch_present : Bool,
  tns : TnsData,
  state : SpecAnalysis,
  x : FixedArray[Double],
  x_off : Int32,
) -> SpecSide {
  let nbits_budget = 8 * nbytes -
    spec_get_nbits_ac(dt, sr, nbytes) -
    bwdet_get_nbits(sr) -
    ltpf_get_nbits(pitch_present) -
    38 -
    tns_get_nbits(tns) -
    11
  let raw_off = state.nbits_off + state.nbits_spare.to_double()
  let clamped_off = if raw_off < -40.0 {
    -40.0
  } else if raw_off > 40.0 {
    40.0
  } else {
    raw_off
  }
  let nbits_off = 0.8 * state.nbits_off + 0.2 * clamped_off
  let g_off = resolve_gain_offset(sr, nbytes)
  let (g_int, g_min, reset_off) = spec_estimate_gain(
    dt,
    sr,
    x,
    x_off,
    nbits_budget,
    nbits_off,
    g_off,
    state.e_q16,
  )
  let nq0 = spec_quantize(dt, sr, g_int, x, x_off)
  let (nbits0, nq1, _lsb0) = spec_compute_nbits(
    dt, sr, nbytes, x, x_off, nq0, 0,
  )
  if reset_off {
    state.nbits_off = 0.0
    state.nbits_spare = 0
  } else {
    state.nbits_off = nbits_off
    state.nbits_spare = nbits_budget - nbits0
  }
  let g_adj = spec_adjust_gain(
    sr,
    g_off + g_int,
    nbits0,
    nbits_budget,
    g_off + g_min,
  )
  let nq_pre = if g_adj != 0 {
    spec_quantize(dt, sr, g_adj, x, x_off)
  } else {
    nq1
  }
  let g_idx = g_int + g_adj + g_off
  let (_nbits_final, nq, lsb_mode) = spec_compute_nbits(
    dt, sr, nbytes, x, x_off, nq_pre, nbits_budget,
  )
  { nq, lsb_mode, g_idx, }
}

///|
fn spec_put_side(
  bits : BitWriter,
  dt : FrameDuration,
  sr : SampleRate,
  side : SpecSide,
) -> Unit {
  let nbits_nq = get_nbits_nq(dt, sr)
  let half = side.nq >> 1
  let nq_code = (if half > 1 { half } else { 1 }) - 1
  bits.put_bits(nq_code.reinterpret_as_uint(), nbits_nq)
  bits.put_bit(if side.lsb_mode { 1 } else { 0 })
  bits.put_bits(side.g_idx.reinterpret_as_uint(), 8)
}

///|
fn spec_encode(
  bits : BitWriter,
  dt : FrameDuration,
  sr : SampleRate,
  bw : Bandwidth,
  nbytes : Int32,
  side : SpecSide,
  x : FixedArray[Double],
  x_off : Int32,
) -> Unit {
  let nf = spec_estimate_noise(dt, bw, x, x_off, side.nq)
  bits.put_bits(nf.reinterpret_as_uint(), 3)
  spec_put_quantized(bits, dt, sr, nbytes, x, x_off, side.nq, side.lsb_mode)
  let nbits_left = bits.get_bits_left()
  if side.lsb_mode {
    spec_put_lsb(bits, nbits_left, x, x_off, side.nq)
  } else {
    spec_put_residual(bits, nbits_left, x, x_off, side.nq)
  }
}

///|
let gain_iq_table : FixedArray[Double] = [
  1.00000000e+00, 1.08571112e+00, 1.17876863e+00, 1.27980221e+00, 1.38949549e+00,
  1.50859071e+00, 1.63789371e+00, 1.77827941e+00, 1.93069773e+00, 2.09617999e+00,
  2.27584593e+00, 2.47091123e+00, 2.68269580e+00, 2.91263265e+00, 3.16227766e+00,
  3.43332002e+00, 3.72759372e+00, 4.04708995e+00, 4.39397056e+00, 4.77058270e+00,
  5.17947468e+00, 5.62341325e+00, 6.10540230e+00, 6.62870316e+00, 7.19685673e+00,
  7.81370738e+00, 8.48342898e+00, 9.21055318e+00,
]

///|
fn resolve_gain_offset(sr : SampleRate, nbytes : Int32) -> Int32 {
  let sr_ind = sr.index()
  let raw = nbytes * 8 / (10 * (1 + sr_ind))
  let capped = if raw < 115 { raw } else { 115 }
  let off = 105 + 5 * (1 + sr_ind) + capped
  if off < 255 {
    off
  } else {
    255
  }
}

///|
fn unquantize_gain(g_int_in : Int32) -> Double {
  let mut g_int = g_int_in
  let mut g = 1.0
  while g_int < 0 {
    g_int += 28
    g *= 0.1
  }
  while g_int >= 28 {
    g_int -= 28
    g *= 10.0
  }
  g * gain_iq_table[g_int]
}

///|
fn resolve_high_rate(sr : SampleRate, nbytes : Int32) -> Bool {
  nbytes > 20 * (1 + sr.index())
}

///|
fn get_nbits_nq(dt : FrameDuration, sr : SampleRate) -> Int32 {
  let ne = encoded_bins(dt, sr)
  4 +
  (if ne > 32 { 1 } else { 0 }) +
  (if ne > 64 { 1 } else { 0 }) +
  (if ne > 128 { 1 } else { 0 }) +
  (if ne > 256 { 1 } else { 0 }) +
  (if ne > 512 { 1 } else { 0 })
}

///|
fn spec_get_side(
  bits : BitReader,
  dt : FrameDuration,
  sr : SampleRate,
) -> SpecSide? {
  let nbits_nq = get_nbits_nq(dt, sr)
  let ne = encoded_bins(dt, sr)
  let nq = (bits.get_bits(nbits_nq).reinterpret_as_int() + 1) << 1
  let lsb_mode = bits.get_bit() != 0
  let g_idx = bits.get_bits(8).reinterpret_as_int()
  if nq > ne {
    None
  } else {
    Some({ nq, lsb_mode, g_idx, })
  }
}

///|
fn get_quantized(
  bits : BitReader,
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  nq : Int32,
  lsb_mode : Bool,
  x : FixedArray[Double],
  x_off : Int32,
) -> Int32? {
  let high_rate = if resolve_high_rate(sr, nbytes) { 1 } else { 0 }
  let ne = encoded_bins(dt, sr)
  let mut nf_seed = 0
  let mut state = 0
  let mut i = 0
  for h = 0; h < 2; h = h + 1 {
    let half_lim = (ne + 2) >> (1 - h)
    let limit = if nq < half_lim { nq } else { half_lim }
    while i < limit {
      let lut_base = ((high_rate * 2 + h) * 256 + state) * 4
      let mut u = 0
      let mut v = 0
      let mut k = 0
      let mut shl = 0
      let mut s = bits.get_symbol(
        spectrum_models_low,
        spectrum_models_range,
        spectrum_lookup[lut_base + k],
      )
      if lsb_mode && s >= 16 {
        k += 1
        s = bits.get_symbol(
          spectrum_models_low,
          spectrum_models_range,
          spectrum_lookup[lut_base + k],
        )
        shl += 1
      }
      while s >= 16 && shl < 14 {
        u = u | (bits.get_bit() << shl)
        v = v | (bits.get_bit() << shl)
        if k < 3 {
          k += 1
        }
        s = bits.get_symbol(
          spectrum_models_low,
          spectrum_models_range,
          spectrum_lookup[lut_base + k],
        )
        shl += 1
      }
      if s >= 16 {
        return None
      }
      let a = s % 4
      let b = s / 4
      u = u | (a << shl)
      v = v | (b << shl)
      x[x_off + i] = if u != 0 && bits.get_bit() != 0 {
        (-u).to_double()
      } else {
        u.to_double()
      }
      x[x_off + i + 1] = if v != 0 && bits.get_bit() != 0 {
        (-v).to_double()
      } else {
        v.to_double()
      }
      nf_seed = (nf_seed + (u & 0x7FFF) * i + (v & 0x7FFF) * (i + 1)) & 0xFFFF
      let state_add = if k > 1 { 12 + k } else { 1 + (a + b) * (k + 1) }
      state = ((state << 4) + state_add) & 0xFF
      i += 2
    }
  }
  Some(nf_seed)
}

///|
fn get_residual(
  bits : BitReader,
  nbits_in : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  nq : Int32,
) -> Unit {
  let xq_off_1 = 5.0 / 16.0
  let xq_off_2 = 3.0 / 16.0
  let mut nbits = nbits_in
  let mut i = 0
  while i < nq && nbits > 0 {
    let xi = x[x_off + i]
    if xi != 0.0 {
      if bits.get_bit() == 0 {
        x[x_off + i] = xi - (if xi < 0.0 { xq_off_1 } else { xq_off_2 })
      } else {
        x[x_off + i] = xi + (if xi > 0.0 { xq_off_1 } else { xq_off_2 })
      }
      nbits -= 1
    }
    i += 1
  }
}

///|
fn get_lsb(
  bits : BitReader,
  nbits_in : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  nq : Int32,
  nf_seed_in : Int32,
) -> Int32 {
  let mut nbits = nbits_in
  let mut nf_seed = nf_seed_in
  let mut i = 0
  while i < nq && nbits > 0 {
    let xi0 = x[x_off + i]
    let xi1 = x[x_off + i + 1]
    let a = xi0.abs()
    let b = xi1.abs()
    let max_ab = if a > b { a } else { b }
    if max_ab >= 4.0 {
      if nbits > 0 {
        nbits -= 1
        if bits.get_bit() != 0 {
          if a != 0.0 {
            x[x_off + i] = xi0 + (if xi0 < 0.0 { -1.0 } else { 1.0 })
            nf_seed = (nf_seed + i) & 0xFFFF
          } else if nbits > 0 {
            nbits -= 1
            x[x_off + i] = if bits.get_bit() != 0 { -1.0 } else { 1.0 }
            nf_seed = (nf_seed + i) & 0xFFFF
          }
        }
      }
      if nbits > 0 {
        nbits -= 1
        if bits.get_bit() != 0 {
          if b != 0.0 {
            x[x_off + i + 1] = xi1 + (if xi1 < 0.0 { -1.0 } else { 1.0 })
            nf_seed = (nf_seed + i + 1) & 0xFFFF
          } else if nbits > 0 {
            nbits -= 1
            x[x_off + i + 1] = if bits.get_bit() != 0 { -1.0 } else { 1.0 }
            nf_seed = (nf_seed + i + 1) & 0xFFFF
          }
        }
      }
    }
    i += 2
  }
  nf_seed
}

///|
fn unquantize_spec(
  dt : FrameDuration,
  sr : SampleRate,
  g_int : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  nq : Int32,
) -> Double {
  let g = unquantize_gain(g_int)
  let ne = encoded_bins(dt, sr)
  for i = 0; i < nq; i = i + 1 {
    x[x_off + i] = x[x_off + i] * g
  }
  for i = nq; i < ne; i = i + 1 {
    x[x_off + i] = 0.0
  }
  g
}

///|
fn fill_noise(
  dt : FrameDuration,
  bw : Bandwidth,
  nf : Int32,
  nf_seed_in : Int32,
  g : Double,
  x : FixedArray[Double],
  x_off : Int32,
  nq : Int32,
) -> Unit {
  let bw_stop = encoded_bins(dt, bw.to_srate())
  let d = dt.index()
  let w = 1 + (if d >= 2 { 1 } else { 0 }) + (if d >= 3 { 1 } else { 0 })
  let s = g * (8 - nf).to_double() / 16.0
  let mut nf_seed = nf_seed_in
  let mut z = 0
  let mut i = 6 * (1 + d) - w
  let lim1 = if nq < bw_stop { nq } else { bw_stop }
  while i < lim1 {
    z = if x[x_off + i] != 0.0 { 0 } else { z + 1 }
    if z > 2 * w {
      nf_seed = (13849 + nf_seed * 31821) & 0xFFFF
      x[x_off + i - w] = if (nf_seed & 0x8000) != 0 { -s } else { s }
    }
    i += 1
  }
  while i < bw_stop + w {
    z += 1
    if z > 2 * w {
      nf_seed = (13849 + nf_seed * 31821) & 0xFFFF
      x[x_off + i - w] = if (nf_seed & 0x8000) != 0 { -s } else { s }
    }
    i += 1
  }
}

///|
fn spec_decode(
  bits : BitReader,
  dt : FrameDuration,
  sr : SampleRate,
  bw : Bandwidth,
  nbytes : Int32,
  side : SpecSide,
  x : FixedArray[Double],
  x_off : Int32,
) -> Bool {
  let nf = bits.get_bits(3).reinterpret_as_int()
  let nf_seed0 = match
    get_quantized(bits, dt, sr, nbytes, side.nq, side.lsb_mode, x, x_off) {
    None => return false
    Some(seed) => seed
  }
  let nbits_left = bits.get_bits_left()
  let nf_seed = if side.lsb_mode {
    get_lsb(bits, nbits_left, x, x_off, side.nq, nf_seed0)
  } else {
    get_residual(bits, nbits_left, x, x_off, side.nq)
    nf_seed0
  }
  let g_int = side.g_idx - resolve_gain_offset(sr, nbytes)
  let g = unquantize_spec(dt, sr, g_int, x, x_off, side.nq)
  if side.nq > 2 ||
    x[x_off] != 0.0 ||
    x[x_off + 1] != 0.0 ||
    side.g_idx > 0 ||
    nf < 7 {
    fill_noise(dt, bw, nf, nf_seed, g, x, x_off, side.nq)
  }
  true
}
