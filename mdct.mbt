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
// Ported and adapted to MoonBit from google/liblc3 (src/mdct.c).

///|
/// LC3 mixed-radix FFT (5 * 3^n3 * 2^n2) and inverse MDCT with synthesis
/// windowing and overlap-add state update.

///|
fn fft_5(
  x_re : FixedArray[Double],
  x_im : FixedArray[Double],
  y_re : FixedArray[Double],
  y_im : FixedArray[Double],
  n : Int32,
) -> Unit {
  let cos1 = 0.3090169944
  let cos2 = -0.8090169944
  let sin1 = -0.9510565163
  let sin2 = -0.5877852523
  for i = 0; i < n; i = i + 1 {
    let x0_re = x_re[i]
    let x0_im = x_im[i]
    let x1_re = x_re[i + n]
    let x1_im = x_im[i + n]
    let x2_re = x_re[i + 2 * n]
    let x2_im = x_im[i + 2 * n]
    let x3_re = x_re[i + 3 * n]
    let x3_im = x_im[i + 3 * n]
    let x4_re = x_re[i + 4 * n]
    let x4_im = x_im[i + 4 * n]
    let s14_re = x1_re + x4_re
    let s14_im = x1_im + x4_im
    let d14_re = x1_re - x4_re
    let d14_im = x1_im - x4_im
    let s23_re = x2_re + x3_re
    let s23_im = x2_im + x3_im
    let d23_re = x2_re - x3_re
    let d23_im = x2_im - x3_im
    let yi = 5 * i
    y_re[yi] = x0_re + s14_re + s23_re
    y_im[yi] = x0_im + s14_im + s23_im
    y_re[yi + 1] = x0_re +
      s14_re * cos1 -
      d14_im * sin1 +
      s23_re * cos2 -
      d23_im * sin2
    y_im[yi + 1] = x0_im +
      s14_im * cos1 +
      d14_re * sin1 +
      s23_im * cos2 +
      d23_re * sin2
    y_re[yi + 2] = x0_re +
      s14_re * cos2 -
      d14_im * sin2 +
      s23_re * cos1 +
      d23_im * sin1
    y_im[yi + 2] = x0_im +
      s14_im * cos2 +
      d14_re * sin2 +
      s23_im * cos1 -
      d23_re * sin1
    y_re[yi + 3] = x0_re +
      s14_re * cos2 +
      d14_im * sin2 +
      s23_re * cos1 -
      d23_im * sin1
    y_im[yi + 3] = x0_im +
      s14_im * cos2 -
      d14_re * sin2 +
      s23_im * cos1 +
      d23_re * sin1
    y_re[yi + 4] = x0_re +
      s14_re * cos1 +
      d14_im * sin1 +
      s23_re * cos2 +
      d23_im * sin2
    y_im[yi + 4] = x0_im +
      s14_im * cos1 -
      d14_re * sin1 +
      s23_im * cos2 -
      d23_re * sin2
  }
}

///|
fn fft_bf3(
  i3 : Int32,
  x_re : FixedArray[Double],
  x_im : FixedArray[Double],
  y_re : FixedArray[Double],
  y_im : FixedArray[Double],
  n : Int32,
) -> Unit {
  let n3 = if i3 == 0 { 5 } else { 15 }
  let w_re = if i3 == 0 { fft_bf3_0_re } else { fft_bf3_1_re }
  let w_im = if i3 == 0 { fft_bf3_0_im } else { fft_bf3_1_im }
  let stride = n * n3
  let mut x0 = 0
  let mut x1 = stride
  let mut x2 = 2 * stride
  for i = 0; i < n; i = i + 1 {
    let y0 = 3 * n3 * i
    let y1 = y0 + n3
    let y2 = y1 + n3
    for j = 0; j < n3; j = j + 1 {
      let a_re = x_re[x0]
      let a_im = x_im[x0]
      let b_re = x_re[x1]
      let b_im = x_im[x1]
      let c_re = x_re[x2]
      let c_im = x_im[x2]
      x0 += 1
      x1 += 1
      x2 += 1
      let p0 = 2 * j
      let p1 = 2 * (n3 + j)
      let p2 = 2 * (2 * n3 + j)
      y_re[y0 + j] = a_re +
        b_re * w_re[p0] -
        b_im * w_im[p0] +
        c_re * w_re[p0 + 1] -
        c_im * w_im[p0 + 1]
      y_im[y0 + j] = a_im +
        b_im * w_re[p0] +
        b_re * w_im[p0] +
        c_im * w_re[p0 + 1] +
        c_re * w_im[p0 + 1]
      y_re[y1 + j] = a_re +
        b_re * w_re[p1] -
        b_im * w_im[p1] +
        c_re * w_re[p1 + 1] -
        c_im * w_im[p1 + 1]
      y_im[y1 + j] = a_im +
        b_im * w_re[p1] +
        b_re * w_im[p1] +
        c_im * w_re[p1 + 1] +
        c_re * w_im[p1 + 1]
      y_re[y2 + j] = a_re +
        b_re * w_re[p2] -
        b_im * w_im[p2] +
        c_re * w_re[p2 + 1] -
        c_im * w_im[p2 + 1]
      y_im[y2 + j] = a_im +
        b_im * w_re[p2] +
        b_re * w_im[p2] +
        c_im * w_re[p2 + 1] +
        c_re * w_im[p2 + 1]
    }
  }
}

///|
fn fft_bf2(
  i2 : Int32,
  i3 : Int32,
  x_re : FixedArray[Double],
  x_im : FixedArray[Double],
  y_re : FixedArray[Double],
  y_im : FixedArray[Double],
  n : Int32,
) -> Unit {
  let idx = i2 * 3 + i3
  let n2 = fft_bf2_n2[idx]
  let w_off = fft_bf2_offsets[idx]
  let mut x0 = 0
  let mut x1 = n * n2
  for i = 0; i < n; i = i + 1 {
    let y0 = 2 * n2 * i
    let y1 = y0 + n2
    for j = 0; j < n2; j = j + 1 {
      let a_re = x_re[x0]
      let a_im = x_im[x0]
      let b_re = x_re[x1]
      let b_im = x_im[x1]
      x0 += 1
      x1 += 1
      let wr = fft_bf2_re[w_off + j]
      let wi = fft_bf2_im[w_off + j]
      let t_re = b_re * wr - b_im * wi
      let t_im = b_im * wr + b_re * wi
      y_re[y0 + j] = a_re + t_re
      y_im[y0 + j] = a_im + t_im
      y_re[y1 + j] = a_re - t_re
      y_im[y1 + j] = a_im - t_im
    }
  }
}

///|
/// Mixed-radix FFT over `n_total` complex samples (`n_total = 5 * 3^n3 * 2^n2`).
/// Returns `true` if the final output resides in `buf_re/buf_im`, or `false` if
/// it resides in `x_re/x_im`.
fn lc3_fft(
  n_total : Int32,
  x_re : FixedArray[Double],
  x_im : FixedArray[Double],
  buf_re : FixedArray[Double],
  buf_im : FixedArray[Double],
) -> Bool {
  let mut n = n_total / 5
  fft_5(x_re, x_im, buf_re, buf_im, n)
  let mut in_buf = true
  let mut i3 = 0
  while (n & (n - 1)) != 0 {
    n = n / 3
    if in_buf {
      fft_bf3(i3, buf_re, buf_im, x_re, x_im, n)
    } else {
      fft_bf3(i3, x_re, x_im, buf_re, buf_im, n)
    }
    in_buf = !in_buf
    i3 += 1
  }
  let mut i2 = 0
  while n > 1 {
    n = n >> 1
    if in_buf {
      fft_bf2(i2, i3, buf_re, buf_im, x_re, x_im, n)
    } else {
      fft_bf2(i2, i3, x_re, x_im, buf_re, buf_im, n)
    }
    in_buf = !in_buf
    i2 += 1
  }
  in_buf
}

///|
fn imdct_pre_fft(
  rot_idx : Int32,
  x : FixedArray[Double],
  x_off : Int32,
  z_re : FixedArray[Double],
  z_im : FixedArray[Double],
) -> Unit {
  let n4 = mdct_rot_n4[rot_idx]
  let w_base = mdct_rot_offsets[rot_idx]
  let mut x0 = x_off
  let mut x1 = x_off + 2 * n4
  let mut w0 = w_base
  let mut w1 = w_base + n4
  let mut y0 = 0
  let mut y1 = n4
  while x0 < x1 {
    let u0 = x[x0]
    x0 += 1
    x1 -= 1
    let u1 = x[x1]
    let v0 = x[x0]
    x0 += 1
    x1 -= 1
    let v1 = x[x1]
    let uw_re = mdct_rot_re[w0]
    let uw_im = mdct_rot_im[w0]
    w0 += 1
    w1 -= 1
    let vw_re = mdct_rot_re[w1]
    let vw_im = mdct_rot_im[w1]
    z_re[y0] = -u0 * uw_re - u1 * uw_im
    z_im[y0] = -u1 * uw_re + u0 * uw_im
    y0 += 1
    y1 -= 1
    z_re[y1] = -v1 * vw_re - v0 * vw_im
    z_im[y1] = -v0 * vw_re + v1 * vw_im
  }
}

///|
fn imdct_post_fft(
  rot_idx : Int32,
  z_re : FixedArray[Double],
  z_im : FixedArray[Double],
  y : FixedArray[Double],
) -> Unit {
  let n4 = mdct_rot_n4[rot_idx]
  let w_base = mdct_rot_offsets[rot_idx]
  let mut x0 = 0
  let mut x1 = n4
  let mut w0 = w_base
  let mut w1 = w_base + n4
  let mut y0 = 0
  let mut y1 = 2 * n4
  while x0 < x1 {
    let uz_re = z_re[x0]
    let uz_im = z_im[x0]
    x0 += 1
    x1 -= 1
    let vz_re = z_re[x1]
    let vz_im = z_im[x1]
    let uw_re = mdct_rot_re[w0]
    let uw_im = mdct_rot_im[w0]
    w0 += 1
    w1 -= 1
    let vw_re = mdct_rot_re[w1]
    let vw_im = mdct_rot_im[w1]
    y[y0] = uz_re * uw_im - uz_im * uw_re
    y0 += 1
    y1 -= 1
    y[y1] = uz_re * uw_re + uz_im * uw_im
    y1 -= 1
    y[y1] = vz_re * vw_im - vz_im * vw_re
    y[y0] = vz_re * vw_re + vz_im * vw_im
    y0 += 1
  }
}

///|
fn imdct_window(
  dt : FrameDuration,
  sr : SampleRate,
  t : FixedArray[Double],
  d : FixedArray[Double],
  d_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let table_idx = dt.index() * 5 + sr.index()
  let win_base = mdct_win_offsets[table_idx]
  let _ = mdct_win_len[table_idx]
  let n4 = frame_samples(dt, sr) >> 1
  let nd = mdct_delay_samples(dt, sr)
  let mut w2 = win_base
  let mut w0 = win_base + 3 * n4
  let mut w1 = w0
  let mut x0 = d_off + nd - n4
  let mut x1 = x0
  let mut y0 = y_off + nd - n4
  let mut y1 = y0
  let mut y2 = d_off + nd
  let mut y3 = d_off
  let mut ti = 0
  while y0 > y_off {
    y0 -= 1
    x0 -= 1
    y[y0] = d[x0] - t[ti] * mdct_win_data[w1]
    w1 += 1
    w0 -= 1
    y[y1] = d[x1] + t[ti] * mdct_win_data[w0]
    y1 += 1
    x1 += 1
    ti += 1
  }
  while y1 < y_off + nd {
    w0 -= 1
    y[y1] = d[x1] + t[ti] * mdct_win_data[w0]
    y1 += 1
    x1 += 1
    ti += 1
  }
  while y1 < y_off + 2 * n4 {
    w0 -= 1
    y[y1] = t[ti] * mdct_win_data[w0]
    y1 += 1
    y2 -= 1
    d[y2] = t[ti] * mdct_win_data[w2]
    w2 += 1
    ti += 1
  }
  while y2 > y3 {
    w0 -= 1
    d[y3] = t[ti] * mdct_win_data[w0]
    y3 += 1
    y2 -= 1
    d[y2] = t[ti] * mdct_win_data[w2]
    w2 += 1
    ti += 1
  }
}

///|
fn mdct_fwd_window(
  dt : FrameDuration,
  sr : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  d : FixedArray[Double],
  d_off : Int32,
  y : FixedArray[Double],
) -> Unit {
  let table_idx = dt.index() * 5 + sr.index()
  let win_base = mdct_win_offsets[table_idx]
  let ns = frame_samples(dt, sr)
  let nd = mdct_delay_samples(dt, sr)
  let mut w0 = win_base
  let mut w1 = win_base + ns
  let mut w2 = w1
  let mut w3 = w2 + nd
  let mut x0 = x_off + ns - nd
  let mut x1 = x0
  let mut y0 = ns >> 1
  let mut y1 = y0
  let mut d0 = d_off
  let mut d1 = d_off + nd
  while x1 > x_off {
    y0 -= 1
    x1 -= 1
    w1 -= 1
    y[y0] = d[d0] * mdct_win_data[w0] - x[x1] * mdct_win_data[w1]
    w0 += 1
    let xv = x[x0]
    x0 += 1
    d[d0] = xv
    d0 += 1
    y[y1] = xv * mdct_win_data[w2]
    y1 += 1
    w2 += 1
  }
  let mut x1_r = x_off + ns
  while x0 < x1_r {
    y0 -= 1
    d1 -= 1
    w1 -= 1
    let d1_old = d[d1]
    y[y0] = d[d0] * mdct_win_data[w0] - d1_old * mdct_win_data[w1]
    w0 += 1
    let xv0 = x[x0]
    x0 += 1
    d[d0] = xv0
    d0 += 1
    x1_r -= 1
    let xv1 = x[x1_r]
    d[d1] = xv1
    w3 -= 1
    y[y1] = xv0 * mdct_win_data[w2] + xv1 * mdct_win_data[w3]
    y1 += 1
    w2 += 1
  }
}

///|
fn mdct_pre_fft(
  rot_idx : Int32,
  x : FixedArray[Double],
  y_re : FixedArray[Double],
  y_im : FixedArray[Double],
) -> Unit {
  let n4 = mdct_rot_n4[rot_idx]
  let w_base = mdct_rot_offsets[rot_idx]
  let mut x0 = 0
  let mut x1 = 2 * n4
  let mut w0 = w_base
  let mut w1 = w_base + n4
  let mut y0 = 0
  let mut y1 = n4
  while x0 < x1 {
    x1 -= 1
    let xr1 = x[x1]
    let xr0 = x[x0]
    x0 += 1
    let uw_re = mdct_rot_re[w0]
    let uw_im = mdct_rot_im[w0]
    w0 += 1
    y_re[y0] = -xr1 * uw_re + xr0 * uw_im
    y_im[y0] = xr0 * uw_re + xr1 * uw_im
    y0 += 1
    x1 -= 1
    let vr1 = x[x1]
    let vr0 = x[x0]
    x0 += 1
    w1 -= 1
    let vw_re = mdct_rot_re[w1]
    let vw_im = mdct_rot_im[w1]
    y1 -= 1
    y_re[y1] = -vr1 * vw_im + vr0 * vw_re
    y_im[y1] = -vr0 * vw_im - vr1 * vw_re
  }
}

///|
fn mdct_post_fft(
  rot_idx : Int32,
  x_re : FixedArray[Double],
  x_im : FixedArray[Double],
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let n4 = mdct_rot_n4[rot_idx]
  let n8 = n4 >> 1
  let w_base = mdct_rot_offsets[rot_idx]
  let mut w0 = w_base + n8
  let mut w1 = w0 - 1
  let mut x0 = n8
  let mut x1 = x0 - 1
  let mut y0 = y_off + n4
  let mut y1 = y0
  while y1 > y_off {
    let u0 = x_im[x0] * mdct_rot_im[w0] + x_re[x0] * mdct_rot_re[w0]
    let u1 = x_re[x1] * mdct_rot_im[w1] - x_im[x1] * mdct_rot_re[w1]
    let v0 = x_re[x0] * mdct_rot_im[w0] - x_im[x0] * mdct_rot_re[w0]
    let v1 = x_im[x1] * mdct_rot_im[w1] + x_re[x1] * mdct_rot_re[w1]
    y[y0] = u0
    y0 += 1
    y[y0] = u1
    y0 += 1
    y1 -= 1
    y[y1] = v0
    y1 -= 1
    y[y1] = v1
    x0 += 1
    x1 -= 1
    w0 += 1
    w1 -= 1
  }
}

///|
/// Forward MDCT transform with analysis windowing, delay state update, and optional downsampling.
/// `y[y_off..]` may safely alias `x[x_off..]`.
fn mdct_forward(
  dt : FrameDuration,
  sr : SampleRate,
  sr_dst : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  d : FixedArray[Double],
  d_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let table_idx = dt.index() * 5 + sr.index()
  let ns = frame_samples(dt, sr)
  let ns_dst = frame_samples(dt, sr_dst)
  let n_half = ns >> 1
  let t : FixedArray[Double] = FixedArray::make(ns, 0.0)
  let z_re : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let z_im : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let buf_re : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let buf_im : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  mdct_fwd_window(dt, sr, x, x_off, d, d_off, t)
  mdct_pre_fft(table_idx, t, z_re, z_im)
  let in_buf = lc3_fft(n_half, z_re, z_im, buf_re, buf_im)
  if in_buf {
    mdct_post_fft(table_idx, buf_re, buf_im, y, y_off)
  } else {
    mdct_post_fft(table_idx, z_re, z_im, y, y_off)
  }
  if ns != ns_dst {
    let scale = (ns_dst.to_double() / ns.to_double()).sqrt()
    for i = 0; i < ns_dst; i = i + 1 {
      y[y_off + i] = y[y_off + i] * scale
    }
  }
}

///|
fn mdct_inverse(
  dt : FrameDuration,
  sr : SampleRate,
  sr_src : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  d : FixedArray[Double],
  d_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let table_idx = dt.index() * 5 + sr.index()
  let ns = frame_samples(dt, sr)
  let ns_src = frame_samples(dt, sr_src)
  let n_half = ns >> 1
  let z_re : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let z_im : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let buf_re : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let buf_im : FixedArray[Double] = FixedArray::make(n_half, 0.0)
  let t : FixedArray[Double] = FixedArray::make(ns, 0.0)
  imdct_pre_fft(table_idx, x, x_off, z_re, z_im)
  let in_buf = lc3_fft(n_half, z_re, z_im, buf_re, buf_im)
  if in_buf {
    imdct_post_fft(table_idx, buf_re, buf_im, t)
  } else {
    imdct_post_fft(table_idx, z_re, z_im, t)
  }
  if ns != ns_src {
    let scale = (ns.to_double() / ns_src.to_double()).sqrt()
    for i = 0; i < ns; i = i + 1 {
      t[i] = t[i] * scale
    }
  }
  imdct_window(dt, sr, t, d, d_off, y, y_off)
}
