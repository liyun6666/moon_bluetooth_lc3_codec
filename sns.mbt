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
// Ported and adapted to MoonBit from google/liblc3 (src/sns.c).

///|
/// LC3 Spectral Noise Shaping (SNS) bitstream decoding, MPVQ de-enumeration,
/// 16-point inverse DCT-II, band interpolation, and spectral envelope synthesis.

///|
priv struct SnsData {
  lfcb : Int32
  hfcb : Int32
  shape : Int32
  gain : Int32
  idx_a : Int32
  idx_b : Int32
  ls_a : Bool
  ls_b : Bool
}

///|
/// Normative 16x16 orthonormal DCT-II matrix used in LC3 SNS residual decoding.
let dct16_m : FixedArray[Double] = [
  2.50000000e-01, 3.51850934e-01, 3.46759961e-01, 3.38329500e-01, 3.26640741e-01,
  3.11806253e-01, 2.93968901e-01, 2.73300467e-01, 2.50000000e-01, 2.24291897e-01,
  1.96423740e-01, 1.66663915e-01, 1.35299025e-01, 1.02631132e-01, 6.89748448e-02,
  3.46542923e-02, 2.50000000e-01, 3.38329500e-01, 2.93968901e-01, 2.24291897e-01,
  1.35299025e-01, 3.46542923e-02, -6.89748448e-02, -1.66663915e-01, -2.50000000e-01,
  -3.11806253e-01, -3.46759961e-01, -3.51850934e-01, -3.26640741e-01, -2.73300467e-01,
  -1.96423740e-01, -1.02631132e-01, 2.50000000e-01, 3.11806253e-01, 1.96423740e-01,
  3.46542923e-02, -1.35299025e-01, -2.73300467e-01, -3.46759961e-01, -3.38329500e-01,
  -2.50000000e-01, -1.02631132e-01, 6.89748448e-02, 2.24291897e-01, 3.26640741e-01,
  3.51850934e-01, 2.93968901e-01, 1.66663915e-01, 2.50000000e-01, 2.73300467e-01,
  6.89748448e-02, -1.66663915e-01, -3.26640741e-01, -3.38329500e-01, -1.96423740e-01,
  3.46542923e-02, 2.50000000e-01, 3.51850934e-01, 2.93968901e-01, 1.02631132e-01,
  -1.35299025e-01, -3.11806253e-01, -3.46759961e-01, -2.24291897e-01, 2.50000000e-01,
  2.24291897e-01, -6.89748448e-02, -3.11806253e-01, -3.26640741e-01, -1.02631132e-01,
  1.96423740e-01, 3.51850934e-01, 2.50000000e-01, -3.46542923e-02, -2.93968901e-01,
  -3.38329500e-01, -1.35299025e-01, 1.66663915e-01, 3.46759961e-01, 2.73300467e-01,
  2.50000000e-01, 1.66663915e-01, -1.96423740e-01, -3.51850934e-01, -1.35299025e-01,
  2.24291897e-01, 3.46759961e-01, 1.02631132e-01, -2.50000000e-01, -3.38329500e-01,
  -6.89748448e-02, 2.73300467e-01, 3.26640741e-01, 3.46542923e-02, -2.93968901e-01,
  -3.11806253e-01, 2.50000000e-01, 1.02631132e-01, -2.93968901e-01, -2.73300467e-01,
  1.35299025e-01, 3.51850934e-01, 6.89748448e-02, -3.11806253e-01, -2.50000000e-01,
  1.66663915e-01, 3.46759961e-01, 3.46542923e-02, -3.26640741e-01, -2.24291897e-01,
  1.96423740e-01, 3.38329500e-01, 2.50000000e-01, 3.46542923e-02, -3.46759961e-01,
  -1.02631132e-01, 3.26640741e-01, 1.66663915e-01, -2.93968901e-01, -2.24291897e-01,
  2.50000000e-01, 2.73300467e-01, -1.96423740e-01, -3.11806253e-01, 1.35299025e-01,
  3.38329500e-01, -6.89748448e-02, -3.51850934e-01, 2.50000000e-01, -3.46542923e-02,
  -3.46759961e-01, 1.02631132e-01, 3.26640741e-01, -1.66663915e-01, -2.93968901e-01,
  2.24291897e-01, 2.50000000e-01, -2.73300467e-01, -1.96423740e-01, 3.11806253e-01,
  1.35299025e-01, -3.38329500e-01, -6.89748448e-02, 3.51850934e-01, 2.50000000e-01,
  -1.02631132e-01, -2.93968901e-01, 2.73300467e-01, 1.35299025e-01, -3.51850934e-01,
  6.89748448e-02, 3.11806253e-01, -2.50000000e-01, -1.66663915e-01, 3.46759961e-01,
  -3.46542923e-02, -3.26640741e-01, 2.24291897e-01, 1.96423740e-01, -3.38329500e-01,
  2.50000000e-01, -1.66663915e-01, -1.96423740e-01, 3.51850934e-01, -1.35299025e-01,
  -2.24291897e-01, 3.46759961e-01, -1.02631132e-01, -2.50000000e-01, 3.38329500e-01,
  -6.89748448e-02, -2.73300467e-01, 3.26640741e-01, -3.46542923e-02, -2.93968901e-01,
  3.11806253e-01, 2.50000000e-01, -2.24291897e-01, -6.89748448e-02, 3.11806253e-01,
  -3.26640741e-01, 1.02631132e-01, 1.96423740e-01, -3.51850934e-01, 2.50000000e-01,
  3.46542923e-02, -2.93968901e-01, 3.38329500e-01, -1.35299025e-01, -1.66663915e-01,
  3.46759961e-01, -2.73300467e-01, 2.50000000e-01, -2.73300467e-01, 6.89748448e-02,
  1.66663915e-01, -3.26640741e-01, 3.38329500e-01, -1.96423740e-01, -3.46542923e-02,
  2.50000000e-01, -3.51850934e-01, 2.93968901e-01, -1.02631132e-01, -1.35299025e-01,
  3.11806253e-01, -3.46759961e-01, 2.24291897e-01, 2.50000000e-01, -3.11806253e-01,
  1.96423740e-01, -3.46542923e-02, -1.35299025e-01, 2.73300467e-01, -3.46759961e-01,
  3.38329500e-01, -2.50000000e-01, 1.02631132e-01, 6.89748448e-02, -2.24291897e-01,
  3.26640741e-01, -3.51850934e-01, 2.93968901e-01, -1.66663915e-01, 2.50000000e-01,
  -3.38329500e-01, 2.93968901e-01, -2.24291897e-01, 1.35299025e-01, -3.46542923e-02,
  -6.89748448e-02, 1.66663915e-01, -2.50000000e-01, 3.11806253e-01, -3.46759961e-01,
  3.51850934e-01, -3.26640741e-01, 2.73300467e-01, -1.96423740e-01, 1.02631132e-01,
  2.50000000e-01, -3.51850934e-01, 3.46759961e-01, -3.38329500e-01, 3.26640741e-01,
  -3.11806253e-01, 2.93968901e-01, -2.73300467e-01, 2.50000000e-01, -2.24291897e-01,
  1.96423740e-01, -1.66663915e-01, 1.35299025e-01, -1.02631132e-01, 6.89748448e-02,
  -3.46542923e-02,
]

///|
fn dct16_inverse(x : FixedArray[Double], y : FixedArray[Double]) -> Unit {
  for i = 0; i < 16; i = i + 1 {
    let mut acc = 0.0
    let row = i * 16
    for j = 0; j < 16; j = j + 1 {
      acc += x[j] * dct16_m[row + j]
    }
    y[i] = acc
  }
}

///|
fn sns_get_data(bits : BitReader) -> SnsData? {
  let lfcb = bits.get_bits(5).reinterpret_as_int()
  let hfcb = bits.get_bits(5).reinterpret_as_int()
  let shape_msb = bits.get_bit()
  let mut gain = bits.get_bits(1 + shape_msb).reinterpret_as_int()
  let ls_a = bits.get_bit() != 0
  let mux_code = bits.get_bits(25 - shape_msb).reinterpret_as_int()
  if shape_msb == 0 {
    let size_a = 2390004
    if mux_code >= size_a * 14 {
      return None
    }
    let idx_a = mux_code % size_a
    let q = mux_code / size_a
    let shape = if q < 2 { 1 } else { 0 }
    if shape == 0 {
      let idx_b = (q - 2) / 2
      let ls_b = (q - 2) % 2 != 0
      Some({ lfcb, hfcb, shape, gain, idx_a, idx_b, ls_a, ls_b, })
    } else {
      gain = (gain << 1) + q % 2
      Some({ lfcb, hfcb, shape, gain, idx_a, idx_b: 0, ls_a, ls_b: false, })
    }
  } else {
    let size_a = 15158272
    if mux_code >= size_a + 1549824 {
      return None
    }
    let shape = 2 + (if mux_code >= size_a { 1 } else { 0 })
    if shape == 2 {
      Some({
        lfcb,
        hfcb,
        shape,
        gain,
        idx_a: mux_code,
        idx_b: 0,
        ls_a,
        ls_b: false,
      })
    } else {
      let rem = mux_code - size_a
      let idx_a = rem / 2
      gain = (gain << 1) + rem % 2
      Some({ lfcb, hfcb, shape, gain, idx_a, idx_b: 0, ls_a, ls_b: false, })
    }
  }
}

///|
fn deenum_mvpq(
  idx_in : Int32,
  ls_in : Bool,
  npulses_in : Int32,
  c : FixedArray[Int32],
  c_off : Int32,
  n : Int32,
) -> Unit {
  let mut idx = idx_in
  let mut ls = ls_in
  let mut npulses = npulses_in
  let mut i = n - 1
  let mut pos = c_off
  while i >= 0 && idx != 0 {
    let mut ci = 0
    while idx < sns_mpvq_offsets[i * 11 + (npulses - ci)] {
      ci += 1
    }
    idx -= sns_mpvq_offsets[i * 11 + (npulses - ci)]
    c[pos] = if ls { -ci } else { ci }
    pos += 1
    npulses -= ci
    if ci > 0 {
      ls = (idx & 1) != 0
      idx = idx >> 1
    }
    i -= 1
  }
  if i >= 0 {
    c[pos] = if ls { -npulses } else { npulses }
    pos += 1
    i -= 1
  }
  while i >= 0 {
    c[pos] = 0
    pos += 1
    i -= 1
  }
}

///|
fn sns_deenumerate(data : SnsData, c : FixedArray[Int32]) -> Unit {
  let npulses_a = match data.shape {
    0 => 10
    1 => 10
    2 => 8
    _ => 6
  }
  let len_a = if data.shape < 2 { 10 } else { 16 }
  deenum_mvpq(data.idx_a, data.ls_a, npulses_a, c, 0, len_a)
  if data.shape == 0 {
    deenum_mvpq(data.idx_b, data.ls_b, 1, c, 10, 6)
  } else if data.shape == 1 {
    for i = 10; i < 16; i = i + 1 {
      c[i] = 0
    }
  }
}

///|
fn sns_normalize(c : FixedArray[Int32], cn : FixedArray[Double]) -> Unit {
  let mut c2_sum = 0.0
  for i = 0; i < 16; i = i + 1 {
    let v = c[i].to_double()
    c2_sum += v * v
  }
  let inv = 1.0 / c2_sum.sqrt()
  for i = 0; i < 16; i = i + 1 {
    cn[i] = c[i].to_double() * inv
  }
}

///|
fn sns_unquantize(
  lfcb_idx : Int32,
  hfcb_idx : Int32,
  cn : FixedArray[Double],
  shape : Int32,
  gain_idx : Int32,
  scf : FixedArray[Double],
) -> Unit {
  let g = sns_vq_gains[sns_vq_gain_offsets[shape] + gain_idx]
  dct16_inverse(cn, scf)
  let lf_off = lfcb_idx * 8
  let hf_off = hfcb_idx * 8
  for i = 0; i < 8; i = i + 1 {
    scf[i] = sns_lfcb[lf_off + i] + g * scf[i]
  }
  for i = 8; i < 16; i = i + 1 {
    scf[i] = sns_hfcb[hf_off + (i - 8)] + g * scf[i]
  }
}

///|
fn sns_spectral_shaping_inv(
  dt : FrameDuration,
  sr : SampleRate,
  scf_q : FixedArray[Double],
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let scf : FixedArray[Double] = FixedArray::make(LC3_MAX_BANDS, 0.0)
  let mut s0 = 0.0
  let mut s1 = -scf_q[0]
  scf[0] = s1
  scf[1] = s1
  for i = 0; i < 15; i = i + 1 {
    s0 = s1
    s1 = -scf_q[i + 1]
    let diff = s1 - s0
    scf[4 * i + 2] = s0 + 0.125 * diff
    scf[4 * i + 3] = s0 + 0.375 * diff
    scf[4 * i + 4] = s0 + 0.625 * diff
    scf[4 * i + 5] = s0 + 0.875 * diff
  }
  let tail_diff = s1 - s0
  scf[62] = s1 + 0.125 * tail_diff
  scf[63] = s1 + 0.375 * tail_diff
  let table_idx = dt.index() * 5 + sr.index()
  let nb = num_bands_table[table_idx]
  let n4 = if nb < 32 { 32 % nb } else { 0 }
  let n2 = if nb < 32 { nb - n4 } else { LC3_MAX_BANDS - nb }
  for i4 = 0; i4 < n4; i4 = i4 + 1 {
    scf[i4] = 0.25 *
      (scf[4 * i4] + scf[4 * i4 + 1] + scf[4 * i4 + 2] + scf[4 * i4 + 3])
  }
  for i2 = n4; i2 < n4 + n2; i2 = i2 + 1 {
    let base = 2 * (n4 + i2)
    scf[i2] = 0.5 * (scf[base] + scf[base + 1])
  }
  let rem = nb - n4 - n2
  let dst0 = n4 + n2
  let src0 = 4 * n4 + 2 * n2
  for k = 0; k < rem; k = k + 1 {
    scf[dst0 + k] = scf[src0 + k]
  }
  let lim_off = band_lim_offsets[table_idx]
  let mut i = 0
  for ib = 0; ib < nb; ib = ib + 1 {
    let g_sns = @math.pow(2.0, -scf[ib])
    let lim_end = band_lim_data[lim_off + ib + 1]
    while i < lim_end {
      y[y_off + i] = x[x_off + i] * g_sns
      i += 1
    }
  }
}

///|
fn sns_synthesize(
  dt : FrameDuration,
  sr : SampleRate,
  data : SnsData,
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let c : FixedArray[Int32] = FixedArray::make(16, 0)
  let cn : FixedArray[Double] = FixedArray::make(16, 0.0)
  let scf : FixedArray[Double] = FixedArray::make(16, 0.0)
  sns_deenumerate(data, c)
  sns_normalize(c, cn)
  sns_unquantize(data.lfcb, data.hfcb, cn, data.shape, data.gain, scf)
  sns_spectral_shaping_inv(dt, sr, scf, x, x_off, y, y_off)
}
