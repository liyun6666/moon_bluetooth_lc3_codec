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
