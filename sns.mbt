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
let dct16_mt : FixedArray[Double] = FixedArray::makei(256, fn(k) {
  let i = k / 16
  let j = k % 16
  dct16_m[j * 16 + i]
})

///|
let sns_tilt_table : FixedArray[Double] = FixedArray::makei(5 * LC3_MAX_BANDS, fn(
  idx,
) {
  let sr_i = idx / LC3_MAX_BANDS
  let i = idx % LC3_MAX_BANDS
  let g_tilt = (14 + 4 * sr_i).to_double()
  @math.pow(10.0, i.to_double() * g_tilt / 630.0)
})

///|
let sns_floor_min : Double = @math.pow(2.0, -32.0)

///|
priv struct SnsEncScratch {
  scf : FixedArray[Double]
  e : FixedArray[Double]
  r : FixedArray[Double]
  x : FixedArray[Double]
  xm : FixedArray[Double]
  c0 : FixedArray[Int32]
  c1 : FixedArray[Int32]
  c2 : FixedArray[Int32]
  c3 : FixedArray[Int32]
  cn0 : FixedArray[Double]
  cn1 : FixedArray[Double]
  cn2 : FixedArray[Double]
  cn3 : FixedArray[Double]
  ce : FixedArray[Double]
  shaping_scf : FixedArray[Double]
}

///|
fn SnsEncScratch::new() -> SnsEncScratch {
  {
    scf: FixedArray::make(16, 0.0),
    e: FixedArray::make(LC3_MAX_BANDS, 0.0),
    r: FixedArray::make(16, 0.0),
    x: FixedArray::make(16, 0.0),
    xm: FixedArray::make(16, 0.0),
    c0: FixedArray::make(16, 0),
    c1: FixedArray::make(16, 0),
    c2: FixedArray::make(16, 0),
    c3: FixedArray::make(16, 0),
    cn0: FixedArray::make(16, 0.0),
    cn1: FixedArray::make(16, 0.0),
    cn2: FixedArray::make(16, 0.0),
    cn3: FixedArray::make(16, 0.0),
    ce: FixedArray::make(2, 0.0),
    shaping_scf: FixedArray::make(LC3_MAX_BANDS, 0.0),
  }
}

///|
priv struct SnsDecScratch {
  c : FixedArray[Int32]
  cn : FixedArray[Double]
  scf : FixedArray[Double]
  shaping_scf : FixedArray[Double]
}

///|
fn SnsDecScratch::new() -> SnsDecScratch {
  {
    c: FixedArray::make(16, 0),
    cn: FixedArray::make(16, 0.0),
    scf: FixedArray::make(16, 0.0),
    shaping_scf: FixedArray::make(LC3_MAX_BANDS, 0.0),
  }
}

///|
fn dct16_row_dot(
  row_mat : FixedArray[Double],
  row : Int32,
  x : FixedArray[Double],
) -> Double {
  let mut acc = 0.0
  acc += x[0] * row_mat[row]
  acc += x[1] * row_mat[row + 1]
  acc += x[2] * row_mat[row + 2]
  acc += x[3] * row_mat[row + 3]
  acc += x[4] * row_mat[row + 4]
  acc += x[5] * row_mat[row + 5]
  acc += x[6] * row_mat[row + 6]
  acc += x[7] * row_mat[row + 7]
  acc += x[8] * row_mat[row + 8]
  acc += x[9] * row_mat[row + 9]
  acc += x[10] * row_mat[row + 10]
  acc += x[11] * row_mat[row + 11]
  acc += x[12] * row_mat[row + 12]
  acc += x[13] * row_mat[row + 13]
  acc += x[14] * row_mat[row + 14]
  acc += x[15] * row_mat[row + 15]
  acc
}

///|
fn dct16_forward(x : FixedArray[Double], y : FixedArray[Double]) -> Unit {
  for i = 0; i < 16; i = i + 1 {
    y[i] = dct16_row_dot(dct16_mt, i * 16, x)
  }
}

///|
fn dct16_inverse(x : FixedArray[Double], y : FixedArray[Double]) -> Unit {
  for i = 0; i < 16; i = i + 1 {
    y[i] = dct16_row_dot(dct16_m, i * 16, x)
  }
}

///|
fn sns_put_data(bits : BitWriter, data : SnsData) -> Unit {
  bits.put_bits(data.lfcb.reinterpret_as_uint(), 5)
  bits.put_bits(data.hfcb.reinterpret_as_uint(), 5)
  let shape_msb = data.shape >> 1
  bits.put_bit(shape_msb)
  if shape_msb == 0 {
    let size_a = 2390004
    let submode = data.shape & 1
    let mux_high = if submode == 0 {
      2 * (data.idx_b + 1) + (if data.ls_b { 1 } else { 0 })
    } else {
      data.gain & 1
    }
    let mux_code = mux_high * size_a + data.idx_a
    bits.put_bits((data.gain >> submode).reinterpret_as_uint(), 1)
    bits.put_bit(if data.ls_a { 1 } else { 0 })
    bits.put_bits(mux_code.reinterpret_as_uint(), 25)
  } else {
    let size_a = 15158272
    let submode = data.shape & 1
    let mux_code = if submode == 0 {
      data.idx_a
    } else {
      size_a + 2 * data.idx_a + (data.gain & 1)
    }
    bits.put_bits((data.gain >> submode).reinterpret_as_uint(), 2)
    bits.put_bit(if data.ls_a { 1 } else { 0 })
    bits.put_bits(mux_code.reinterpret_as_uint(), 24)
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
fn sns_enum_mvpq(
  c : FixedArray[Int32],
  c_off : Int32,
  n : Int32,
) -> (Int32, Bool) {
  let mut i = 0
  let mut ci = c[c_off + n - 1]
  while ci == 0 && i < n - 1 {
    i += 1
    ci = c[c_off + n - 1 - i]
  }
  let mut idx = 0
  let mut ls = ci < 0
  let mut j = if ci < 0 { -ci } else { ci }
  i += 1
  while i < n {
    ci = c[c_off + n - 1 - i]
    if ci != 0 {
      idx = (idx << 1) | (if ls { 1 } else { 0 })
      ls = ci < 0
    }
    let jj = if j < 10 { j } else { 10 }
    idx += sns_mpvq_offsets[i * 11 + jj]
    j += if ci < 0 { -ci } else { ci }
    i += 1
  }
  (idx, ls)
}

///|
fn sns_enumerate(
  shape : Int32,
  c : FixedArray[Int32],
) -> (Int32, Bool, Int32, Bool) {
  let len_a = if shape < 2 { 10 } else { 16 }
  let (idx_a, ls_a) = sns_enum_mvpq(c, 0, len_a)
  if shape == 0 {
    let (idx_b, ls_b) = sns_enum_mvpq(c, 10, 6)
    (idx_a, ls_a, idx_b, ls_b)
  } else {
    (idx_a, ls_a, 0, false)
  }
}

///|
fn sns_compute_scale_factors_buf(
  dt : FrameDuration,
  sr : SampleRate,
  eb : FixedArray[Double],
  att : Bool,
  scf : FixedArray[Double],
  e : FixedArray[Double],
) -> Unit {
  let table_idx = dt.index() * 5 + sr.index()
  let nb = num_bands_table[table_idx]
  let n4 = if nb < 32 { 32 % nb } else { 0 }
  let n2 = if nb < 32 { nb - n4 } else { LC3_MAX_BANDS - nb }
  for i4 = 0; i4 < n4; i4 = i4 + 1 {
    let v = eb[i4]
    e[4 * i4] = v
    e[4 * i4 + 1] = v
    e[4 * i4 + 2] = v
    e[4 * i4 + 3] = v
  }
  for i2 = n4; i2 < n4 + n2; i2 = i2 + 1 {
    let v = eb[i2]
    let base = 2 * (n4 + i2)
    e[base] = v
    e[base + 1] = v
  }
  let rem = nb - n4 - n2
  let src0 = n4 + n2
  let dst0 = 4 * n4 + 2 * n2
  for k = 0; k < rem; k = k + 1 {
    e[dst0 + k] = eb[src0 + k]
  }
  let tilt_base = sr.index() * LC3_MAX_BANDS
  let mut e_prev = e[0]
  let mut e_cur = e[0]
  let mut e_sum = 0.0
  for i = 0; i < LC3_MAX_BANDS; i = i + 1 {
    let e_next = if i + 1 < LC3_MAX_BANDS { e[i + 1] } else { e_cur }
    let ge = sns_tilt_table[tilt_base + i]
    let v = (e_prev * 0.25 + e_cur * 0.5 + e_next * 0.25) * ge
    e[i] = v
    e_sum += v
    e_prev = e_cur
    e_cur = e_next
  }
  let floor_a = e_sum * (1.0e-4 / 64.0)
  let noise_floor = if floor_a > sns_floor_min {
    floor_a
  } else {
    sns_floor_min
  }
  let inv_ln2 = 1.0 / 0.69314718055994530942
  for i = 0; i < LC3_MAX_BANDS; i = i + 1 {
    let v = if e[i] > noise_floor { e[i] } else { noise_floor }
    e[i] = @math.ln(v) * inv_ln2 * 0.5
  }
  let mut scf_sum = 0.0
  scf[0] = (e[0] + e[4]) * (1.0 / 12.0) +
    (e[0] + e[3]) * (2.0 / 12.0) +
    (e[1] + e[2]) * (3.0 / 12.0)
  scf_sum += scf[0]
  for i = 1; i < 15; i = i + 1 {
    scf[i] = (e[4 * i - 1] + e[4 * i + 4]) * (1.0 / 12.0) +
      (e[4 * i] + e[4 * i + 3]) * (2.0 / 12.0) +
      (e[4 * i + 1] + e[4 * i + 2]) * (3.0 / 12.0)
    scf_sum += scf[i]
  }
  scf[15] = (e[59] + e[63]) * (1.0 / 12.0) +
    (e[60] + e[63]) * (2.0 / 12.0) +
    (e[61] + e[62]) * (3.0 / 12.0)
  scf_sum += scf[15]
  let scf_mean = scf_sum / 16.0
  for i = 0; i < 16; i = i + 1 {
    scf[i] = 0.85 * (scf[i] - scf_mean)
  }
  if !att {
    return
  }
  let s1_0 = scf[0]
  let s2_0 = scf[1]
  let s3_0 = scf[2]
  let s4_0 = scf[3]
  let mut s0 = 0.0
  let mut s1 = s1_0
  let mut s2 = s2_0
  let mut s3 = s3_0
  let mut s4 = s4_0
  let mut sn = s1 + s2 + s3
  scf[0] = sn / 3.0
  sn += s4
  scf[1] = sn / 4.0
  let mut att_sum = scf[0] + scf[1]
  for i = 2; i < 14; i = i + 1 {
    s0 = s1
    s1 = s2
    s2 = s3
    s3 = s4
    s4 = scf[i + 2]
    sn += s4
    scf[i] = sn / 5.0
    att_sum += scf[i]
    sn -= s0
  }
  scf[14] = sn / 4.0
  sn -= s1
  scf[15] = sn / 3.0
  att_sum += scf[14] + scf[15]
  let att_mean = att_sum / 16.0
  let att_scale = if dt == Dt7m5 { 0.3 } else { 0.5 }
  for i = 0; i < 16; i = i + 1 {
    scf[i] = att_scale * (scf[i] - att_mean)
  }
}

///|
fn sns_resolve_codebooks(scf : FixedArray[Double]) -> (Int32, Int32) {
  let mut lfcb_idx = 0
  let mut hfcb_idx = 0
  let mut dl_best = 0.0
  let mut dh_best = 0.0
  for icb = 0; icb < 32; icb = icb + 1 {
    let off = icb * 8
    let mut dl = 0.0
    let mut dh = 0.0
    for i = 0; i < 8; i = i + 1 {
      let el = scf[i] - sns_lfcb[off + i]
      let eh = scf[8 + i] - sns_hfcb[off + i]
      dl += el * el
      dh += eh * eh
    }
    if icb == 0 || dl < dl_best {
      lfcb_idx = icb
      dl_best = dl
    }
    if icb == 0 || dh < dh_best {
      hfcb_idx = icb
      dh_best = dh
    }
  }
  (lfcb_idx, hfcb_idx)
}

///|
fn sns_add_pulse(
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Int32],
  y_off : Int32,
  n : Int32,
  start : Int32,
  end : Int32,
  ce : FixedArray[Double],
) -> Unit {
  for _k = start; _k < end; _k = _k + 1 {
    let c0 = ce[0] + x[x_off]
    let mut best_c2 = c0 * c0
    let mut best_e = ce[1] + (2 * y[y_off] + 1).to_double()
    let mut nbest = 0
    for i = 1; i < n; i = i + 1 {
      let ci = ce[0] + x[x_off + i]
      let c2 = ci * ci
      let e = ce[1] + (2 * y[y_off + i] + 1).to_double()
      if c2 * best_e > e * best_c2 {
        best_c2 = c2
        best_e = e
        nbest = i
      }
    }
    ce[0] = ce[0] + x[x_off + nbest]
    ce[1] = ce[1] + (2 * y[y_off + nbest] + 1).to_double()
    y[y_off + nbest] = y[y_off + nbest] + 1
  }
}

///|
fn sns_quantize_buf(
  scf : FixedArray[Double],
  lfcb_idx : Int32,
  hfcb_idx : Int32,
  sc : SnsEncScratch,
) -> (FixedArray[Int32], FixedArray[Double], Int32, Int32) {
  let r = sc.r
  let x = sc.x
  let lf_off = lfcb_idx * 8
  let hf_off = hfcb_idx * 8
  for i = 0; i < 8; i = i + 1 {
    r[i] = scf[i] - sns_lfcb[lf_off + i]
    r[8 + i] = scf[8 + i] - sns_hfcb[hf_off + i]
  }
  dct16_forward(r, x)
  let xm = sc.xm
  let mut xm_sum = 0.0
  for i = 0; i < 16; i = i + 1 {
    let v = x[i].abs()
    xm[i] = v
    xm_sum += v
  }
  let denom = if xm_sum > 1.0e-31 { xm_sum } else { 1.0e-31 }
  let proj = 5.0 / denom
  let c0 = sc.c0
  let c1 = sc.c1
  let c2 = sc.c2
  let c3 = sc.c3
  let ce = sc.ce
  ce[0] = 0.0
  ce[1] = 0.0
  let mut npulses = 0
  for i = 0; i < 16; i = i + 1 {
    let p = (xm[i] * proj).floor().to_int()
    c3[i] = p
    npulses += p
    ce[0] = ce[0] + p.to_double() * xm[i]
    ce[1] = ce[1] + (p * p).to_double()
  }
  sns_add_pulse(xm, 0, c3, 0, 16, npulses, 6, ce)
  npulses = 6
  for i = 0; i < 16; i = i + 1 {
    c2[i] = c3[i]
  }
  sns_add_pulse(xm, 0, c2, 0, 16, npulses, 8, ce)
  npulses = 8
  for i = 0; i < 10; i = i + 1 {
    c1[i] = c2[i]
  }
  for i = 10; i < 16; i = i + 1 {
    c1[i] = 0
    npulses -= c2[i]
    ce[0] = ce[0] - c2[i].to_double() * xm[i]
    ce[1] = ce[1] - (c2[i] * c2[i]).to_double()
  }
  sns_add_pulse(xm, 0, c1, 0, 10, npulses, 10, ce)
  for i = 0; i < 16; i = i + 1 {
    c0[i] = c1[i]
  }
  sns_add_pulse(xm, 10, c0, 10, 6, 0, 1, ce)
  let cands : FixedArray[FixedArray[Int32]] = [c0, c1, c2, c3]
  let cns : FixedArray[FixedArray[Double]] = [sc.cn0, sc.cn1, sc.cn2, sc.cn3]
  for ic = 0; ic < 4; ic = ic + 1 {
    for j = 0; j < 16; j = j + 1 {
      if x[j] < 0.0 {
        cands[ic][j] = -cands[ic][j]
      }
    }
    sns_normalize(cands[ic], cns[ic])
  }
  let gain_counts : FixedArray[Int32] = [2, 4, 4, 8]
  let mut shape_idx = 0
  let mut gain_idx = 0
  let mut mse_min = 1.0e300
  for ic = 0; ic < 4; ic = ic + 1 {
    let g_off = sns_vq_gain_offsets[ic]
    let g_cnt = gain_counts[ic]
    let mut cmse_min = 1.0e300
    let mut cg_idx = 0
    for ig = 0; ig < g_cnt; ig = ig + 1 {
      let g = sns_vq_gains[g_off + ig]
      let mut mse = 0.0
      for i = 0; i < 16; i = i + 1 {
        let diff = x[i] - g * cns[ic][i]
        mse += diff * diff
      }
      if mse < cmse_min {
        cmse_min = mse
        cg_idx = ig
      }
    }
    if cmse_min < mse_min {
      mse_min = cmse_min
      shape_idx = ic
      gain_idx = cg_idx
    }
  }
  (cands[shape_idx], cns[shape_idx], shape_idx, gain_idx)
}

///|
fn sns_spectral_shaping_buf(
  dt : FrameDuration,
  sr : SampleRate,
  scf_q : FixedArray[Double],
  inv : Bool,
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
  scf : FixedArray[Double],
) -> Unit {
  let mut s0 = 0.0
  let mut s1 = if inv { -scf_q[0] } else { scf_q[0] }
  scf[0] = s1
  scf[1] = s1
  for i = 0; i < 15; i = i + 1 {
    s0 = s1
    s1 = if inv { -scf_q[i + 1] } else { scf_q[i + 1] }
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
fn sns_analyze_scratch(
  dt : FrameDuration,
  sr : SampleRate,
  eb : FixedArray[Double],
  att : Bool,
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
  sc : SnsEncScratch,
) -> SnsData {
  sns_compute_scale_factors_buf(dt, sr, eb, att, sc.scf, sc.e)
  let (lfcb, hfcb) = sns_resolve_codebooks(sc.scf)
  let (c, cn, shape, gain) = sns_quantize_buf(sc.scf, lfcb, hfcb, sc)
  sns_unquantize(lfcb, hfcb, cn, shape, gain, sc.scf)
  let (idx_a, ls_a, idx_b, ls_b) = sns_enumerate(shape, c)
  sns_spectral_shaping_buf(
    dt,
    sr,
    sc.scf,
    false,
    x,
    x_off,
    y,
    y_off,
    sc.shaping_scf,
  )
  { lfcb, hfcb, shape, gain, idx_a, idx_b, ls_a, ls_b, }
}

///|
fn sns_synthesize_scratch(
  dt : FrameDuration,
  sr : SampleRate,
  data : SnsData,
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
  sc : SnsDecScratch,
) -> Unit {
  sns_deenumerate(data, sc.c)
  sns_normalize(sc.c, sc.cn)
  sns_unquantize(data.lfcb, data.hfcb, sc.cn, data.shape, data.gain, sc.scf)
  sns_spectral_shaping_buf(
    dt,
    sr,
    sc.scf,
    true,
    x,
    x_off,
    y,
    y_off,
    sc.shaping_scf,
  )
}
