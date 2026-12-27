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
// Ported and adapted to MoonBit from google/liblc3 (src/ltpf.c).

///|
/// LC3 Long-Term Postfilter (LTPF) bitstream decoding and fractional-delay
/// zero-pole synthesis filter with smooth frame-boundary cross-fading.

///|
priv struct LtpfData {
  active : Bool
  pitch_index : Int32
}

///|
priv struct LtpfSynthesis {
  mut active : Bool
  mut pitch : Int32
  c : FixedArray[Double]
  c_cur : FixedArray[Double]
  x : FixedArray[Double]
  x0_0 : FixedArray[Double]
  x0_1 : FixedArray[Double]
  x0_prev : FixedArray[Double]
  u : FixedArray[Double]
}

///|
fn LtpfSynthesis::new() -> LtpfSynthesis {
  {
    active: false,
    pitch: 0,
    c: FixedArray::make(24, 0.0),
    c_cur: FixedArray::make(24, 0.0),
    x: FixedArray::make(12, 0.0),
    x0_0: FixedArray::make(12, 0.0),
    x0_1: FixedArray::make(12, 0.0),
    x0_prev: FixedArray::make(12, 0.0),
    u: FixedArray::make(12, 0.0),
  }
}

///|
/// Resampling FIR coefficients (Q15) to 12.8 kHz for 8/16/32/24/48 kHz inputs.
let ltpf_h_8k_12k8_q15 : FixedArray[Int32] = [
  214, 417, -1052, -4529, 26233, -4529, -1052, 417, 214, 0, 180, 0, -1522, -2427,
  24506, -5289, 0, 763, 156, -28, 92, -323, -1361, 0, 19741, -3885, 1317, 861, 0,
  -61, 0, -457, -752, 1873, 13068, 0, 2389, 598, -213, -79, -61, -398, 0, 2686, 5997,
  5997, 2686, 0, -398, -61, -79, -213, 598, 2389, 0, 13068, 1873, -752, -457, 0,
  -61, 0, 861, 1317, -3885, 19741, 0, -1361, -323, 92, -28, 156, 763, 0, -5289, 24506,
  -2427, -1522, 0, 180,
]

///|
let ltpf_h_16k_12k8_q15 : FixedArray[Int32] = [
  -61, 214, -398, 417, 0, -1052, 2686, -4529, 5997, 26233, 5997, -4529, 2686, -1052,
  0, 417, -398, 214, -61, 0, -79, 180, -213, 0, 598, -1522, 2389, -2427, 0, 24506,
  13068, -5289, 1873, 0, -752, 763, -457, 156, 0, -28, -61, 92, 0, -323, 861, -1361,
  1317, 0, -3885, 19741, 19741, -3885, 0, 1317, -1361, 861, -323, 0, 92, -61, -28,
  0, 156, -457, 763, -752, 0, 1873, -5289, 13068, 24506, 0, -2427, 2389, -1522, 598,
  0, -213, 180, -79,
]

///|
let ltpf_h_32k_12k8_q15 : FixedArray[Int32] = [
  -30, -31, 46, 107, 0, -199, -162, 209, 430, 0, -681, -526, 658, 1343, 0, -2264,
  -1943, 2999, 9871, 13116, 9871, 2999, -1943, -2264, 0, 1343, 658, -526, -681, 0,
  430, 209, -162, -199, 0, 107, 46, -31, -30, 0, -14, -39, 0, 90, 78, -106, -229,
  0, 382, 299, -376, -761, 0, 1194, 937, -1214, -2644, 0, 6534, 12253, 12253, 6534,
  0, -2644, -1214, 937, 1194, 0, -761, -376, 299, 382, 0, -229, -106, 78, 90, 0,
  -39, -14,
]

///|
let ltpf_h_24k_12k8_q15 : FixedArray[Int32] = [
  -50, 19, 143, -93, -290, 278, 485, -658, -701, 1396, 901, -3019, -1042, 10276,
  17488, 10276, -1042, -3019, 901, 1396, -701, -658, 485, 278, -290, -93, 143, 19,
  -50, 0, -46, 0, 141, -45, -305, 185, 543, -501, -854, 1153, 1249, -2619, -1908,
  8712, 17358, 11772, 0, -3319, 480, 1593, -504, -796, 399, 367, -261, -142, 138,
  40, -52, -5, -41, -17, 133, 0, -304, 91, 574, -334, -959, 878, 1516, -2143, -2590,
  7118, 16971, 13161, 1202, -3495, 0, 1731, -267, -908, 287, 445, -215, -188, 125,
  62, -52, -12, -34, -30, 120, 41, -291, 0, 577, -164, -1015, 585, 1697, -1618, -3084,
  5534, 16337, 14406, 2544, -3526, -523, 1800, 0, -985, 152, 509, -156, -230, 104,
  83, -48, -19, -26, -41, 103, 76, -265, -83, 554, 0, -1023, 288, 1791, -1070, -3393,
  3998, 15474, 15474, 3998, -3393, -1070, 1791, 288, -1023, 0, 554, -83, -265, 76,
  103, -41, -26, -19, -48, 83, 104, -230, -156, 509, 152, -985, 0, 1800, -523, -3526,
  2544, 14406, 16337, 5534, -3084, -1618, 1697, 585, -1015, -164, 577, 0, -291, 41,
  120, -30, -34, -12, -52, 62, 125, -188, -215, 445, 287, -908, -267, 1731, 0, -3495,
  1202, 13161, 16971, 7118, -2590, -2143, 1516, 878, -959, -334, 574, 91, -304, 0,
  133, -17, -41, -5, -52, 40, 138, -142, -261, 367, 399, -796, -504, 1593, 480, -3319,
  0, 11772, 17358, 8712, -1908, -2619, 1249, 1153, -854, -501, 543, 185, -305, -45,
  141, 0, -46,
]

///|
let ltpf_h_48k_12k8_q15 : FixedArray[Int32] = [
  -13, -25, -20, 10, 51, 71, 38, -47, -133, -145, -42, 139, 277, 242, 0, -329, -511,
  -351, 144, 698, 895, 450, -535, -1510, -1697, -521, 1999, 5138, 7737, 8744, 7737,
  5138, 1999, -521, -1697, -1510, -535, 450, 895, 698, 144, -351, -511, -329, 0,
  242, 277, 139, -42, -145, -133, -47, 38, 71, 51, 10, -20, -25, -13, 0, -9, -23,
  -24, 0, 41, 71, 52, -23, -115, -152, -78, 92, 254, 272, 76, -251, -493, -427, 0,
  576, 900, 624, -262, -1309, -1763, -954, 1272, 4356, 7203, 8679, 8169, 5886, 2767,
  0, -1542, -1660, -809, 240, 848, 796, 292, -252, -507, -398, -82, 199, 288, 183,
  0, -130, -145, -71, 20, 69, 60, 20, -15, -26, -17, -3, -6, -20, -26, -8, 31, 67,
  62, 0, -94, -152, -108, 45, 223, 287, 143, -167, -454, -480, -134, 439, 866, 758,
  0, -1071, -1748, -1295, 601, 3559, 6580, 8485, 8485, 6580, 3559, 601, -1295, -1748,
  -1071, 0, 758, 866, 439, -134, -480, -454, -167, 143, 287, 223, 45, -108, -152,
  -94, 0, 62, 67, 31, -8, -26, -20, -6, -3, -17, -26, -15, 20, 60, 69, 20, -71, -145,
  -130, 0, 183, 288, 199, -82, -398, -507, -252, 292, 796, 848, 240, -809, -1660,
  -1542, 0, 2767, 5886, 8169, 8679, 7203, 4356, 1272, -954, -1763, -1309, -262, 624,
  900, 576, 0, -427, -493, -251, 76, 272, 254, 92, -78, -152, -115, -23, 52, 71,
  41, 0, -24, -23, -9,
]

///|
let ltpf_h4_q15 : FixedArray[Int32] = [
  6877, 19121, 6877, 0, 3506, 18025, 11000, 220, 1300, 15048, 15048, 1300, 220, 11000,
  18025, 3506,
]

///|
let ltpf_h4_corr : FixedArray[Double] = [
  1.53572770e-02, -4.72963246e-02, 8.35788573e-02, 8.98638285e-01, 8.35788573e-02,
  -4.72963246e-02, 1.53572770e-02, 0.0, 2.74547165e-03, 4.59833449e-03, -7.54404636e-02,
  8.17488686e-01, 3.30182571e-01, -1.05835916e-01, 2.86823405e-02, -2.87456116e-03,
  -3.00125103e-03, 2.95038503e-02, -1.30305021e-01, 6.03297008e-01, 6.03297008e-01,
  -1.30305021e-01, 2.95038503e-02, -3.00125103e-03, -2.87456116e-03, 2.86823405e-02,
  -1.05835916e-01, 3.30182571e-01, 8.17488686e-01, -7.54404636e-02, 4.59833449e-03,
  2.74547165e-03,
]

///|
priv struct LtpfAnalysis {
  mut active : Bool
  mut pitch : Int32
  mut nc0 : Double
  mut nc1 : Double
  mut hp50_s1 : Int64
  mut hp50_s2 : Int64
  x_12k8 : FixedArray[Int32]
  x_12k8_d : FixedArray[Double]
  x_6k4 : FixedArray[Int32]
  x_6k4_d : FixedArray[Double]
  r_98 : FixedArray[Double]
  r_17 : FixedArray[Double]
  u_128 : FixedArray[Int32]
  v_128 : FixedArray[Int32]
  mut tc : Int32
}

///|
fn LtpfAnalysis::new() -> LtpfAnalysis {
  {
    active: false,
    pitch: 0,
    nc0: 0.0,
    nc1: 0.0,
    hp50_s1: 0L,
    hp50_s2: 0L,
    x_12k8: FixedArray::make(384, 0),
    x_12k8_d: FixedArray::make(384, 0.0),
    x_6k4: FixedArray::make(178, 0),
    x_6k4_d: FixedArray::make(178, 0.0),
    r_98: FixedArray::make(98, 0.0),
    r_17: FixedArray::make(17, 0.0),
    u_128: FixedArray::make(128, 0),
    v_128: FixedArray::make(128, 0),
    tc: 0,
  }
}

///|
fn ltpf_get_nbits(pitch_present : Bool) -> Int32 {
  if pitch_present {
    11
  } else {
    1
  }
}

///|
fn ltpf_put_data(bits : BitWriter, data : LtpfData) -> Unit {
  bits.put_bit(if data.active { 1 } else { 0 })
  bits.put_bits(data.pitch_index.reinterpret_as_uint(), 9)
}

///|
fn ltpf_filter_hp50(state : LtpfAnalysis, xn : Int32) -> Int32 {
  let a1 = -2110217691L
  let a2 = 1037111617L
  let b1 = -2110535566L
  let b2 = 1055267782L
  let x64 = xn.to_int64()
  let yn = ((state.hp50_s1 + x64 * b2) >> 30).to_int()
  let y64 = yn.to_int64()
  state.hp50_s1 = state.hp50_s2 + x64 * b1 - y64 * a1
  state.hp50_s2 = x64 * b2 - y64 * a2
  yn
}

///|
fn ltpf_resample_12k8(
  sr : SampleRate,
  state : LtpfAnalysis,
  x : FixedArray[Int32],
  x_off : Int32,
  y : FixedArray[Int32],
  y_off : Int32,
  n : Int32,
) -> Unit {
  let (step, p, h) = match sr {
    Sr8k => (5, 8, ltpf_h_8k_12k8_q15)
    Sr16k => (5, 4, ltpf_h_16k_12k8_q15)
    Sr32k => (5, 2, ltpf_h_32k_12k8_q15)
    Sr24k => (15, 8, ltpf_h_24k_12k8_q15)
    Sr48k => (15, 4, ltpf_h_48k_12k8_q15)
  }
  let w = if step == 5 { 2 * (40 / p) } else { 2 * (120 / p) }
  let base_x = x_off - (w - 1)
  for idx = 0; idx < n; idx = idx + 1 {
    let i = idx * step
    let h_off = i % p * w
    let xn_off = base_x + i / p
    let mut un = 0
    for k = 0; k < w; k = k + 1 {
      un += x[xn_off + k] * h[h_off + k]
    }
    let yn = ltpf_filter_hp50(state, un)
    y[y_off + idx] = (yn + 32768) >> 16
  }
}

///|
fn ltpf_resample_6k4(
  x : FixedArray[Int32],
  x_off : Int32,
  y : FixedArray[Int32],
  y_off : Int32,
  n : Int32,
) -> Unit {
  let mut p = x_off - 1
  for i = 0; i < n; i = i + 1 {
    let v = x[p] * 18477 +
      (x[p - 1] + x[p + 1]) * 15424 +
      (x[p - 2] + x[p + 2]) * 8105
    y[y_off + i] = v >> 16
    p += 2
  }
}

///|
/// Accumulate dot product in IEEE-754 `Double` instead of `Int64`.
/// For Q15/Q14 `int16` LTPF buffers and `n <= 128`, `|sum| <= 2^41 << 2^53`,
/// so every multiply-add and `(v + 32) / 64` floor shift is bit-exact while
/// avoiding per-sample `BigInt` boxing on the JS backend.
fn ltpf_dot_d(
  x : FixedArray[Double],
  a_off : Int32,
  b_off : Int32,
  n : Int32,
) -> Double {
  let mut v = 0.0
  let mut i = 0
  while i + 4 <= n {
    v += x[a_off + i] * x[b_off + i]
    v += x[a_off + i + 1] * x[b_off + i + 1]
    v += x[a_off + i + 2] * x[b_off + i + 2]
    v += x[a_off + i + 3] * x[b_off + i + 3]
    i += 4
  }
  while i < n {
    v += x[a_off + i] * x[b_off + i]
    i += 1
  }
  ((v + 32.0) / 64.0).floor()
}

///|
fn ltpf_correlate_d(
  x : FixedArray[Double],
  a_off : Int32,
  b_off_init : Int32,
  n : Int32,
  y : FixedArray[Double],
  nc : Int32,
) -> Unit {
  let mut b = b_off_init
  for i = 0; i < nc; i = i + 1 {
    y[i] = ltpf_dot_d(x, a_off, b, n)
    b -= 1
  }
}

///|
fn ltpf_argmax(
  x : FixedArray[Double],
  off : Int32,
  n : Int32,
) -> (Int32, Double) {
  let mut arg = 0
  let mut best = x[off]
  for i = 1; i < n; i = i + 1 {
    let v = x[off + i]
    if best < v {
      best = v
      arg = i
    }
  }
  (arg, best)
}

///|
fn ltpf_argmax_weighted(
  x : FixedArray[Double],
  n : Int32,
  w_incr : Double,
) -> (Int32, Double) {
  let mut arg = 0
  let mut best = x[0]
  let mut w_best = best
  let mut w = 1.0 + w_incr
  for i = 1; i < n; i = i + 1 {
    let v = x[i]
    let wv = v * w
    if w_best < wv {
      w_best = wv
      best = v
      arg = i
    }
    w += w_incr
  }
  (arg, best)
}

///|
fn ltpf_interpolate(
  x : FixedArray[Int32],
  x_off : Int32,
  n : Int32,
  d : Int32,
  y : FixedArray[Int32],
) -> Unit {
  let h_off = d * 4
  let h0 = ltpf_h4_q15[h_off]
  let h1 = ltpf_h4_q15[h_off + 1]
  let h2 = ltpf_h4_q15[h_off + 2]
  let h3 = ltpf_h4_q15[h_off + 3]
  for i = 0; i < n; i = i + 1 {
    let p = x_off + i
    let yn = x[p + 1] * h0 + x[p] * h1 + x[p - 1] * h2 + x[p - 2] * h3
    y[i] = yn >> 15
  }
}

///|
fn ltpf_interpolate_corr(
  r : FixedArray[Double],
  re_off : Int32,
  d : Int32,
) -> Double {
  let row = (4 + d) % 4 * 8
  let mut y = 0.0
  let mut h_idx = row
  if d < 0 {
    y = r[re_off - 4] * ltpf_h4_corr[h_idx]
    h_idx += 1
  } else if d > 0 {
    y = r[re_off + 4] * ltpf_h4_corr[row + 7]
  }
  for k = 0; k < 7; k = k + 1 {
    y += r[re_off - 3 + k] * ltpf_h4_corr[h_idx + k]
  }
  y
}

///|
fn ltpf_norm_corr_d(
  x : FixedArray[Double],
  e_a : Double,
  b_off : Int32,
  n : Int32,
  rm : Double,
) -> Double {
  if rm <= 0.0 || e_a <= 0.0 {
    return 0.0
  }
  let e_b = ltpf_dot_d(x, b_off, b_off, n)
  let prod = e_a * e_b
  if prod <= 0.0 {
    0.0
  } else {
    rm / prod.sqrt()
  }
}

///|
fn ltpf_detect_pitch(
  state : LtpfAnalysis,
  x_off : Int32,
  n : Int32,
) -> (Bool, Int32) {
  let r0 = 17
  let nr = 98
  let r = state.r_98
  let k0 = if state.tc > 4 { state.tc - 4 } else { 0 }
  let k1 = if state.tc + 4 < nr - 1 { state.tc + 4 } else { nr - 1 }
  let nk = k1 - k0 + 1
  ltpf_correlate_d(state.x_6k4_d, x_off, x_off - r0, n, r, nr)
  let (t1, rm1) = ltpf_argmax_weighted(r, nr, -0.5 / (nr - 1).to_double())
  let (t2_rel, rm2) = ltpf_argmax(r, k0, nk)
  let t2 = k0 + t2_rel
  let e_a = if rm1 > 0.0 || rm2 > 0.0 {
    ltpf_dot_d(state.x_6k4_d, x_off, x_off, n)
  } else {
    0.0
  }
  let nc1 = ltpf_norm_corr_d(state.x_6k4_d, e_a, x_off - (r0 + t1), n, rm1)
  let nc2 = ltpf_norm_corr_d(state.x_6k4_d, e_a, x_off - (r0 + t2), n, rm2)
  let pick_t1 = nc2 <= 0.85 * nc1
  state.tc = if pick_t1 { t1 } else { t2 }
  let nc_sel = if pick_t1 { nc1 } else { nc2 }
  (nc_sel > 0.6, r0 + state.tc)
}

///|
fn ltpf_refine_pitch(
  x : FixedArray[Double],
  x_off : Int32,
  n : Int32,
  tc : Int32,
  r : FixedArray[Double],
) -> (Int32, Int32) {
  let r0 = if 2 * tc - 4 > 32 { 2 * tc - 4 } else { 32 }
  let r1 = if 2 * tc + 4 < 228 { 2 * tc + 4 } else { 228 }
  let nr = r1 - r0 + 1
  ltpf_correlate_d(x, x_off, x_off - (r0 - 4), n, r, nr + 8)
  let (e_rel, _rm) = ltpf_argmax(r, 4, nr)
  let mut e = r0 + e_rel
  let re_off = e - (r0 - 4)
  let mut f = 0
  let mut dm = ltpf_interpolate_corr(r, re_off, 0)
  for i = 1; i <= 3; i = i + 1 {
    if e >= 127 && ((i & 1) != 0 || e >= 157) {
      continue
    }
    let dp = ltpf_interpolate_corr(r, re_off, i)
    if dp > dm {
      dm = dp
      f = i
    }
    if e > 32 {
      let dn = ltpf_interpolate_corr(r, re_off, -i)
      if dn > dm {
        dm = dn
        f = -i
      }
    }
  }
  if f < 0 {
    e -= 1
    f += 4
  }
  let pitch = 4 * e + f
  let pitch_index = if e < 127 {
    4 * e + f - 128
  } else if e < 157 {
    2 * e + (f >> 1) + 126
  } else {
    e + 283
  }
  (pitch_index, pitch)
}

///|
fn ltpf_analyze(
  dt : FrameDuration,
  sr : SampleRate,
  state : LtpfAnalysis,
  x : FixedArray[Int32],
  x_off : Int32,
) -> (Bool, LtpfData) {
  let z_12k8 = 384
  let mut n_12k8 = (1 + dt.index()) * 32
  for i = 0; i < z_12k8 - n_12k8; i = i + 1 {
    state.x_12k8[i] = state.x_12k8[i + n_12k8]
    state.x_12k8_d[i] = state.x_12k8_d[i + n_12k8]
  }
  let mut p_12k8 = z_12k8 - n_12k8
  ltpf_resample_12k8(sr, state, x, x_off, state.x_12k8, p_12k8, n_12k8)
  for i = p_12k8; i < z_12k8; i = i + 1 {
    state.x_12k8_d[i] = state.x_12k8[i].to_double()
  }
  p_12k8 -= if dt == Dt7m5 { 44 } else { 24 }
  let z_6k4 = 178
  let mut n_6k4 = n_12k8 >> 1
  for i = 0; i < z_6k4 - n_6k4; i = i + 1 {
    state.x_6k4[i] = state.x_6k4[i + n_6k4]
    state.x_6k4_d[i] = state.x_6k4_d[i + n_6k4]
  }
  let mut p_6k4 = z_6k4 - n_6k4
  ltpf_resample_6k4(state.x_12k8, p_12k8, state.x_6k4, p_6k4, n_6k4)
  for i = p_6k4; i < z_6k4; i = i + 1 {
    state.x_6k4_d[i] = state.x_6k4[i].to_double()
  }
  if dt == Dt2m5 {
    p_12k8 -= n_12k8
    p_6k4 -= n_6k4
    n_12k8 += n_12k8
    n_6k4 += n_6k4
  }
  let (pitch_present, tc) = ltpf_detect_pitch(state, p_6k4, n_6k4)
  let mut pitch_index = 0
  let mut pitch = 0
  let mut nc = 0.0
  if pitch_present {
    let (pi, pv) = ltpf_refine_pitch(
      state.x_12k8_d,
      p_12k8,
      n_12k8,
      tc,
      state.r_17,
    )
    pitch_index = pi
    pitch = pv
    let u = state.u_128
    let v = state.v_128
    ltpf_interpolate(state.x_12k8, p_12k8, n_12k8, 0, u)
    ltpf_interpolate(state.x_12k8, p_12k8 - (pitch >> 2), n_12k8, pitch & 3, v)
    let mut uv = 0L
    let mut uu = 0L
    let mut vv = 0L
    for i = 0; i < n_12k8; i = i + 1 {
      let ui = u[i].to_int64()
      let vi = v[i].to_int64()
      uv += ui * vi
      uu += ui * ui
      vv += vi * vi
    }
    let uv_f = ((uv + 32L) >> 6).to_int().to_double()
    let uu_f = ((uu + 32L) >> 6).to_int().to_double()
    let vv_f = ((vv + 32L) >> 6).to_int().to_double()
    let prod = uu_f * vv_f
    nc = if prod > 0.0 { uv_f / prod.sqrt() } else { 0.0 }
  }
  let active = if state.active {
    let pd = (pitch - state.pitch).abs()
    let nc_diff = nc - state.nc0
    pitch_present && (nc > 0.9 || (nc > 0.84 && pd < 8 && nc_diff > -0.1))
  } else {
    pitch_present &&
    (dt == Dt10m || state.nc1 > 0.94) &&
    state.nc0 > 0.94 &&
    nc > 0.94
  }
  state.active = active
  state.pitch = pitch
  state.nc1 = state.nc0
  state.nc0 = nc
  (pitch_present, { active, pitch_index, })
}

///|
fn ltpf_get_data(bits : BitReader) -> LtpfData {
  let active = bits.get_bit() != 0
  let pitch_index = bits.get_bits(9).reinterpret_as_int()
  { active, pitch_index, }
}

///|
fn ltpf_filter_run(
  buf : FixedArray[Double],
  xh_off : Int32,
  nh : Int32,
  lag_in : Int32,
  x0 : FixedArray[Double],
  x_pos : Int32,
  n : Int32,
  c : FixedArray[Double],
  w : Int32,
  fade : Int32,
  u : FixedArray[Double],
) -> Unit {
  let mut g = if fade <= 0 { 1.0 } else { 0.0 }
  let g_incr = ((if fade > 0 { 1 } else { 0 }) - (if fade < 0 { 1 } else { 0 })).to_double() /
    n.to_double()
  for k = 0; k < 12; k = k + 1 {
    u[k] = 0.0
  }
  let lag = lag_in + (w >> 1)
  let mut y_idx = if x_pos - xh_off < lag {
    x_pos + (nh - lag)
  } else {
    x_pos - lag
  }
  let y_end = xh_off + nh - 1
  for j = 0; j < w - 1; j = j + 1 {
    u[j] = 0.0
    let yi = buf[y_idx]
    let xi = x0[j]
    y_idx = if y_idx < y_end { y_idx + 1 } else { xh_off }
    for k = 0; k <= j; k = k + 1 {
      u[j - k] -= yi * c[k]
    }
    for k = 0; k <= j; k = k + 1 {
      u[j - k] += xi * c[w + k]
    }
  }
  u[w - 1] = 0.0
  let mut cur_x = x_pos
  let mut i = 0
  while i < n {
    for j = 0; j < w; j = j + 1 {
      let yi = buf[y_idx]
      let xi = buf[cur_x]
      y_idx = if y_idx < y_end { y_idx + 1 } else { xh_off }
      for k = 0; k < w; k = k + 1 {
        u[(j + (w - 1) - k) % w] -= yi * c[k]
      }
      for k = 0; k < w; k = k + 1 {
        u[(j + (w - 1) - k) % w] += xi * c[w + k]
      }
      buf[cur_x] = xi - g * u[j]
      cur_x += 1
      u[j] = 0.0
      g += g_incr
    }
    i += w
  }
}

///|
fn ltpf_synthesize(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  ltpf : LtpfSynthesis,
  data : LtpfData?,
  buf : FixedArray[Double],
  xh_off : Int32,
  x_off : Int32,
) -> Unit {
  let ns = frame_samples(dt, sr)
  let nh = ns + history_samples(dt, sr)
  let p_idx = match data {
    Some(d) => d.pitch_index
    None => 0
  }
  let pitch_raw = if p_idx >= 440 {
    (p_idx - 283) << 2
  } else if p_idx >= 380 {
    (((p_idx >> 1) - 63) << 2) + ((p_idx & 1) << 1)
  } else {
    (((p_idx >> 2) + 32) << 2) + (p_idx & 3)
  }
  let pitch = (pitch_raw * frame_samples(Dt10m, sr) + 64) / 128
  let d_idx = dt.index()
  let mut nbits = nbytes * 8 * 4 / (1 + d_idx)
  if d_idx == 0 {
    nbits = (6 * nbits + 5) / 10
  } else if d_idx == 1 {
    nbits -= 160
  }
  let sr_idx = sr.index()
  let base_sr = 3 + sr_idx
  let div80 = nbits / 80
  let g_idx = (if div80 > base_sr { div80 } else { base_sr }) - base_sr
  let active = match data {
    Some(d) => d.active && g_idx < 4
    None => false
  }
  let w = ltpf_widths[sr_idx]
  let c = ltpf.c_cur
  let cden_off = ltpf_coeff_offsets[sr_idx * 4 + (pitch & 3)]
  let cnum_idx = if g_idx < 3 { g_idx } else { 3 }
  let cnum_off = ltpf_coeff_offsets[sr_idx * 4 + cnum_idx]
  let g_val = if active { 0.4 - 0.05 * g_idx.to_double() } else { 0.0 }
  for i = 0; i < w; i = i + 1 {
    c[i] = g_val * ltpf_cden_data[cden_off + (w - 1) - i]
    c[w + i] = 0.85 * g_val * ltpf_cnum_data[cnum_off + (w - 1) - i]
  }
  let nt = ns / (1 + d_idx)
  let x0_0 = ltpf.x0_0
  let x0_1 = ltpf.x0_1
  for i = 0; i < w - 1; i = i + 1 {
    x0_0[i] = ltpf.x[i]
    ltpf.x[i] = buf[x_off + ns - (w - 1) + i]
  }
  if active {
    for i = 0; i < w - 1; i = i + 1 {
      x0_1[i] = buf[x_off + nt - (w - 1) + i]
    }
  }
  if !ltpf.active && active {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      pitch / 4,
      x0_0,
      x_off,
      nt,
      c,
      w,
      1,
      ltpf.u,
    )
  } else if ltpf.active && !active {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      ltpf.pitch / 4,
      x0_0,
      x_off,
      nt,
      ltpf.c,
      w,
      -1,
      ltpf.u,
    )
  } else if ltpf.active && active && ltpf.pitch == pitch {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      pitch / 4,
      x0_0,
      x_off,
      nt,
      c,
      w,
      0,
      ltpf.u,
    )
  } else if ltpf.active && active {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      ltpf.pitch / 4,
      x0_0,
      x_off,
      nt,
      ltpf.c,
      w,
      -1,
      ltpf.u,
    )
    let x0_prev = ltpf.x0_prev
    let base_prev = (if x_off <= xh_off { x_off + nh } else { x_off }) - (w - 1)
    for i = 0; i < w - 1; i = i + 1 {
      x0_prev[i] = buf[base_prev + i]
    }
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      pitch / 4,
      x0_prev,
      x_off,
      nt,
      c,
      w,
      1,
      ltpf.u,
    )
  }
  if active && ns > nt {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      pitch / 4,
      x0_1,
      x_off + nt,
      ns - nt,
      c,
      w,
      0,
      ltpf.u,
    )
  }
  ltpf.active = active
  ltpf.pitch = pitch
  for i = 0; i < 2 * w; i = i + 1 {
    ltpf.c[i] = c[i]
  }
}
