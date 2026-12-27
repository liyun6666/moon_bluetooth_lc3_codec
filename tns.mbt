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
// Ported and adapted to MoonBit from google/liblc3 (src/tns.c).

///|
/// LC3 Temporal Noise Shaping (TNS) bitstream decoding and all-pole lattice
/// synthesis filter.

///|
priv struct TnsData {
  nfilters : Int32
  lpc_weighting : Int32
  rc_order : FixedArray[Int32]
  rc : FixedArray[Int32]
}

///|
/// Quantization thresholds: sin(pi * (i + 0.5) / 17) in Q15.
let tns_q_thr : FixedArray[Double] = [
  3023.0 / 32768.0,
  8967.0 / 32768.0,
  14606.0 / 32768.0,
  19747.0 / 32768.0,
  24216.0 / 32768.0,
  27860.0 / 32768.0,
  30555.0 / 32768.0,
  32210.0 / 32768.0,
]

///|
let tns_lag_window : FixedArray[Double] = [
  1.00000000e+00, 9.98028026e-01, 9.92135406e-01, 9.82391584e-01, 9.68910791e-01,
  9.51849807e-01, 9.31404933e-01, 9.07808230e-01, 8.81323137e-01,
]

///|
let tns_subdivisions_table : FixedArray[FixedArray[Int32]] = [
  [3, 10, 20],
  [3, 20, 40],
  [3, 30, 60],
  [3, 40, 80],
  [3, 51, 100],
  [6, 23, 40],
  [6, 43, 80],
  [6, 63, 120],
  [6, 43, 80, 120, 160],
  [6, 53, 100, 150, 200],
  [9, 26, 43, 60],
  [9, 46, 83, 120],
  [9, 66, 123, 180],
  [9, 46, 82, 120, 159, 200, 240],
  [9, 56, 103, 150, 200, 250, 300],
  [12, 34, 57, 80],
  [12, 61, 110, 160],
  [12, 88, 164, 240],
  [12, 61, 110, 160, 213, 266, 320],
  [12, 74, 137, 200, 266, 333, 400],
]

///|
fn tns_subdivisions(dt : FrameDuration, bw : Bandwidth) -> FixedArray[Int32] {
  tns_subdivisions_table[dt.index() * 5 + bw.index()]
}

///|
priv struct TnsEncScratch {
  rc_f : FixedArray[Double]
  c : FixedArray[Double]
  r : FixedArray[Double]
  a0 : FixedArray[Double]
  a1 : FixedArray[Double]
  rc_tmp : FixedArray[Double]
  b0 : FixedArray[Double]
  b1 : FixedArray[Double]
}

///|
fn TnsEncScratch::new() -> TnsEncScratch {
  {
    rc_f: FixedArray::make(16, 0.0),
    c: FixedArray::make(27, 0.0),
    r: FixedArray::make(9, 0.0),
    a0: FixedArray::make(9, 0.0),
    a1: FixedArray::make(9, 0.0),
    rc_tmp: FixedArray::make(8, 0.0),
    b0: FixedArray::make(7, 0.0),
    b1: FixedArray::make(7, 0.0),
  }
}

///|
fn tns_dot(
  x : FixedArray[Double],
  a_off : Int32,
  b_off : Int32,
  n : Int32,
) -> Double {
  let mut v = 0.0
  for i = 0; i < n; i = i + 1 {
    v += x[a_off + i] * x[b_off + i]
  }
  v
}

///|
fn tns_get_nbits(data : TnsData) -> Int32 {
  let mut nbits = 0
  for f = 0; f < data.nfilters; f = f + 1 {
    let mut nbits_2048 = 2048
    let ord = data.rc_order[f]
    if ord > 0 {
      nbits_2048 += tns_order_bits[data.lpc_weighting * 8 + ord - 1]
    }
    for i = 0; i < ord; i = i + 1 {
      nbits_2048 += tns_coeffs_bits[i * 17 + 8 + data.rc[f * 8 + i]]
    }
    nbits += (nbits_2048 + 2047) >> 11
  }
  nbits
}

///|
fn tns_put_data(bits : BitWriter, data : TnsData) -> Unit {
  for f = 0; f < data.nfilters; f = f + 1 {
    let ord = data.rc_order[f]
    bits.put_bit(if ord > 0 { 1 } else { 0 })
    if ord <= 0 {
      continue
    }
    bits.put_symbol(
      tns_order_models_low,
      tns_order_models_range,
      data.lpc_weighting,
      ord - 1,
    )
    for i = 0; i < ord; i = i + 1 {
      bits.put_symbol(
        tns_coeffs_models_low,
        tns_coeffs_models_range,
        i,
        8 + data.rc[f * 8 + i],
      )
    }
  }
}

///|
fn tns_quantize_rc(
  rc : FixedArray[Double],
  maxorder : Int32,
  rc_q : FixedArray[Int32],
  rc_q_off : Int32,
) -> Int32 {
  let mut order = maxorder
  for i = 0; i < maxorder; i = i + 1 {
    let rc_m = rc[i].abs()
    let mut q = if rc_m >= tns_q_thr[4] { 4 } else { 0 }
    let mut j = 0
    while j < 4 && rc_m >= tns_q_thr[q] {
      q += 1
      j += 1
    }
    let signed_q = if rc[i] < 0.0 { -q } else { q }
    rc_q[rc_q_off + i] = signed_q
    if signed_q != 0 {
      order = maxorder
    } else {
      order -= 1
    }
  }
  order
}

///|
fn tns_lpc_reflection_scratch(
  a : FixedArray[Double],
  maxorder : Int32,
  rc : FixedArray[Double],
  b0 : FixedArray[Double],
  b1 : FixedArray[Double],
) -> Unit {
  rc[maxorder - 1] = a[maxorder]
  let mut e = 1.0 - rc[maxorder - 1] * rc[maxorder - 1]
  if e < 1.0e-30 {
    e = 1.0e-30
  }
  for i = 0; i < maxorder - 1; i = i + 1 {
    b1[i] = (a[1 + i] - rc[maxorder - 1] * a[maxorder - 1 - i]) / e
  }
  for k = maxorder - 2; k > 0; k = k - 1 {
    let src = if (k & 1) == 0 { b1 } else { b0 }
    let dst = if (k & 1) == 0 { b0 } else { b1 }
    rc[k] = src[k]
    e = 1.0 - rc[k] * rc[k]
    if e < 1.0e-30 {
      e = 1.0e-30
    }
    for i = 0; i < k; i = i + 1 {
      dst[i] = (src[i] - rc[k] * src[k - 1 - i]) / e
    }
  }
  rc[0] = if (maxorder & 1) == 0 { b1[0] } else { b0[0] }
}

///|
fn tns_forward_filtering(
  dt : FrameDuration,
  bw : Bandwidth,
  rc_order : FixedArray[Int32],
  rc : FixedArray[Double],
  x : FixedArray[Double],
  x_off : Int32,
) -> Unit {
  let nfilters = tns_nfilters(dt, bw)
  let nf = encoded_bins(dt, bw.to_srate()) >> (nfilters - 1)
  let mut ie = 3 * (1 + dt.index())
  let mut st0 = 0.0
  let mut st1 = 0.0
  let mut st2 = 0.0
  let mut st3 = 0.0
  let mut st4 = 0.0
  let mut st5 = 0.0
  let mut st6 = 0.0
  let mut st7 = 0.0
  for f = 0; f < nfilters; f = f + 1 {
    let i0 = ie
    ie = nf * (1 + f)
    let ord = rc_order[f]
    if ord == 0 {
      continue
    }
    let fbase = f * 8
    let rc0 = rc[fbase]
    let rc1 = if ord > 1 { rc[fbase + 1] } else { 0.0 }
    let rc2 = if ord > 2 { rc[fbase + 2] } else { 0.0 }
    let rc3 = if ord > 3 { rc[fbase + 3] } else { 0.0 }
    let rc4 = if ord > 4 { rc[fbase + 4] } else { 0.0 }
    let rc5 = if ord > 5 { rc[fbase + 5] } else { 0.0 }
    let rc6 = if ord > 6 { rc[fbase + 6] } else { 0.0 }
    let rc7 = if ord > 7 { rc[fbase + 7] } else { 0.0 }
    for i = i0; i < ie; i = i + 1 {
      let mut xi = x[x_off + i]
      let mut s1 = xi
      let p0 = st0
      st0 = s1
      s1 = rc0 * xi + p0
      xi += rc0 * p0
      if ord > 1 {
        let p1 = st1
        st1 = s1
        s1 = rc1 * xi + p1
        xi += rc1 * p1
        if ord > 2 {
          let p2 = st2
          st2 = s1
          s1 = rc2 * xi + p2
          xi += rc2 * p2
          if ord > 3 {
            let p3 = st3
            st3 = s1
            s1 = rc3 * xi + p3
            xi += rc3 * p3
            if ord > 4 {
              let p4 = st4
              st4 = s1
              s1 = rc4 * xi + p4
              xi += rc4 * p4
              if ord > 5 {
                let p5 = st5
                st5 = s1
                s1 = rc5 * xi + p5
                xi += rc5 * p5
                if ord > 6 {
                  let p6 = st6
                  st6 = s1
                  s1 = rc6 * xi + p6
                  xi += rc6 * p6
                  if ord > 7 {
                    let p7 = st7
                    st7 = s1
                    xi += rc7 * p7
                  }
                }
              }
            }
          }
        }
      }
      x[x_off + i] = xi
    }
  }
}

///|
fn tns_analyze_scratch(
  dt : FrameDuration,
  bw : Bandwidth,
  nn_flag : Bool,
  nbytes : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  sc : TnsEncScratch,
) -> TnsData {
  let lpc_weighting = tns_resolve_lpc_weighting(dt, nbytes)
  let nfilters = tns_nfilters(dt, bw)
  let maxorder = if dt.index() <= Dt5m.index() { 4 } else { 8 }
  let nsub = if dt.index() >= Dt7m5.index() { 3 } else { 2 }
  let sub = tns_subdivisions(dt, bw)
  let rc_order : FixedArray[Int32] = FixedArray::make(2, 0)
  let rc_q : FixedArray[Int32] = FixedArray::make(16, 0)
  let rc_f = sc.rc_f
  let c = sc.c
  let r = sc.r
  let a0 = sc.a0
  let a1 = sc.a1
  let rc_tmp = sc.rc_tmp
  let mut sub_idx = 0
  let mut ie = sub[0]
  for f = 0; f < nfilters; f = f + 1 {
    for s = 0; s < nsub; s = s + 1 {
      let is_ = ie
      sub_idx += 1
      ie = sub[sub_idx]
      let len = ie - is_
      for k = 0; k <= maxorder; k = k + 1 {
        c[k * 3 + s] = tns_dot(x, x_off + is_, x_off + is_ + k, len - k)
      }
    }
    r[0] = nsub.to_double()
    let e0 = c[0]
    let e1 = c[1]
    let e2 = if nsub == 3 { c[2] } else { 1.0 }
    let zero_e = if nsub == 2 {
      e0 == 0.0 || e1 == 0.0
    } else {
      e0 == 0.0 || e1 == 0.0 || e2 == 0.0
    }
    if zero_e {
      for k = 1; k <= maxorder; k = k + 1 {
        r[k] = 0.0
      }
    } else {
      for k = 1; k <= maxorder; k = k + 1 {
        let sum = if nsub == 2 {
          c[k * 3] / e0 + c[k * 3 + 1] / e1
        } else {
          c[k * 3] / e0 + c[k * 3 + 1] / e1 + c[k * 3 + 2] / e2
        }
        r[k] = sum * tns_lag_window[k]
      }
    }
    // Levinson-Durbin recursion
    a0[0] = 1.0
    let mut err = r[0]
    let mut pred_gain = err
    for k = 1; k <= maxorder; k = k + 1 {
      let src = if (k & 1) == 1 { a0 } else { a1 }
      let dst = if (k & 1) == 1 { a1 } else { a0 }
      let mut rk = -r[k]
      for i = 1; i < k; i = i + 1 {
        rk -= src[i] * r[k - i]
      }
      if err.abs() < 1.0e-30 {
        rk = 0.0
      } else {
        rk = rk / err
      }
      err *= 1.0 - rk * rk
      dst[0] = 1.0
      for i = 1; i < k; i = i + 1 {
        dst[i] = src[i] + rk * src[k - i]
      }
      dst[k] = rk
    }
    pred_gain = if err > 1.0e-30 { pred_gain / err } else { 1.0 }
    rc_order[f] = 0
    if !nn_flag && pred_gain > 1.5 {
      // maxorder is 4 or 8 (even), so final LPC coefficients always reside in a0
      if lpc_weighting != 0 && pred_gain < 2.0 {
        let gamma = 1.0 - 0.15 * (2.0 - pred_gain) / 0.5
        let mut g = 1.0
        for i = 1; i <= maxorder; i = i + 1 {
          g *= gamma
          a0[i] = a0[i] * g
        }
      }
      tns_lpc_reflection_scratch(a0, maxorder, rc_tmp, sc.b0, sc.b1)
      let ord = tns_quantize_rc(rc_tmp, maxorder, rc_q, f * 8)
      rc_order[f] = ord
      if ord > 0 {
        tns_unquantize_rc(rc_q, f * 8, ord, rc_f, f * 8)
      }
    }
  }
  tns_forward_filtering(dt, bw, rc_order, rc_f, x, x_off)
  { nfilters, lpc_weighting, rc_order, rc: rc_q, }
}

///|
/// Quantized reflection coefficient reconstruction values: sin(pi * i / 17) in Q15.
let tns_q_inv : FixedArray[Double] = [
  0.0 / 32768.0,
  6021.0 / 32768.0,
  11837.0 / 32768.0,
  17250.0 / 32768.0,
  22076.0 / 32768.0,
  26149.0 / 32768.0,
  29333.0 / 32768.0,
  31517.0 / 32768.0,
  32628.0 / 32768.0,
]

///|
fn tns_resolve_lpc_weighting(dt : FrameDuration, nbytes : Int32) -> Int32 {
  if nbytes * 8 < 120 * (1 + dt.index()) {
    1
  } else {
    0
  }
}

///|
fn tns_nfilters(dt : FrameDuration, bw : Bandwidth) -> Int32 {
  1 + (if dt.index() >= 1 && bw.index() >= 3 { 1 } else { 0 })
}

///|
fn tns_get_data(
  bits : BitReader,
  dt : FrameDuration,
  bw : Bandwidth,
  nbytes : Int32,
) -> TnsData? {
  let nfilters = tns_nfilters(dt, bw)
  let lpc_weighting = tns_resolve_lpc_weighting(dt, nbytes)
  let rc_order : FixedArray[Int32] = FixedArray::make(2, 0)
  let rc : FixedArray[Int32] = FixedArray::make(16, 0)
  for f = 0; f < nfilters; f = f + 1 {
    let active = bits.get_bit()
    if active == 0 {
      rc_order[f] = 0
      continue
    }
    let ord = 1 +
      bits.get_symbol(
        tns_order_models_low, tns_order_models_range, lpc_weighting,
      )
    if dt.index() <= 1 && ord > 4 {
      return None
    }
    rc_order[f] = ord
    for i = 0; i < ord; i = i + 1 {
      rc[f * 8 + i] = bits.get_symbol(
          tns_coeffs_models_low, tns_coeffs_models_range, i,
        ) -
        8
    }
  }
  Some({ nfilters, lpc_weighting, rc_order, rc, })
}

///|
fn tns_unquantize_rc(
  rc_q : FixedArray[Int32],
  rc_q_off : Int32,
  order : Int32,
  rc : FixedArray[Double],
  rc_off : Int32,
) -> Unit {
  for i = 0; i < order; i = i + 1 {
    let q = rc_q[rc_q_off + i]
    let mag = tns_q_inv[if q < 0 { -q } else { q }]
    rc[rc_off + i] = if q < 0 { -mag } else { mag }
  }
}

///|
fn tns_synthesize_scratch(
  dt : FrameDuration,
  bw : Bandwidth,
  data : TnsData,
  x : FixedArray[Double],
  x_off : Int32,
  rc : FixedArray[Double],
) -> Unit {
  for f = 0; f < data.nfilters; f = f + 1 {
    let ord = data.rc_order[f]
    let fbase = f * 8
    if ord > 0 {
      tns_unquantize_rc(data.rc, fbase, ord, rc, fbase)
    }
    for k = ord; k < 8; k = k + 1 {
      rc[fbase + k] = 0.0
    }
  }
  let nfilters = tns_nfilters(dt, bw)
  let nf = encoded_bins(dt, bw.to_srate()) >> (nfilters - 1)
  let mut ie = 3 * (1 + dt.index())
  let mut s0 = 0.0
  let mut s1 = 0.0
  let mut s2 = 0.0
  let mut s3 = 0.0
  let mut s4 = 0.0
  let mut s5 = 0.0
  let mut s6 = 0.0
  let mut s7 = 0.0
  for f = 0; f < nfilters; f = f + 1 {
    let i0 = ie
    ie = nf * (1 + f)
    let ord = data.rc_order[f]
    if ord == 0 {
      continue
    }
    let fbase = f * 8
    if ord <= 4 {
      let rc0 = rc[fbase]
      let rc1 = rc[fbase + 1]
      let rc2 = rc[fbase + 2]
      let rc3 = rc[fbase + 3]
      for i = i0; i < ie; i = i + 1 {
        let mut xi = x[x_off + i] - s3 * rc3
        xi -= s2 * rc2
        s3 = s2 + rc2 * xi
        xi -= s1 * rc1
        s2 = s1 + rc1 * xi
        xi -= s0 * rc0
        s1 = s0 + rc0 * xi
        s0 = xi
        x[x_off + i] = xi
      }
      if ord <= 3 {
        s3 = 0.0
      }
      if ord <= 2 {
        s2 = 0.0
      }
      if ord <= 1 {
        s1 = 0.0
      }
    } else {
      let rc0 = rc[fbase]
      let rc1 = rc[fbase + 1]
      let rc2 = rc[fbase + 2]
      let rc3 = rc[fbase + 3]
      let rc4 = rc[fbase + 4]
      let rc5 = rc[fbase + 5]
      let rc6 = rc[fbase + 6]
      let rc7 = rc[fbase + 7]
      for i = i0; i < ie; i = i + 1 {
        let mut xi = x[x_off + i] - s7 * rc7
        xi -= s6 * rc6
        s7 = s6 + rc6 * xi
        xi -= s5 * rc5
        s6 = s5 + rc5 * xi
        xi -= s4 * rc4
        s5 = s4 + rc4 * xi
        xi -= s3 * rc3
        s4 = s3 + rc3 * xi
        xi -= s2 * rc2
        s3 = s2 + rc2 * xi
        xi -= s1 * rc1
        s2 = s1 + rc1 * xi
        xi -= s0 * rc0
        s1 = s0 + rc0 * xi
        s0 = xi
        x[x_off + i] = xi
      }
      if ord <= 7 {
        s7 = 0.0
      }
      if ord <= 6 {
        s6 = 0.0
      }
      if ord <= 5 {
        s5 = 0.0
      }
    }
  }
}
