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

///|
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
  let sc = MdctScratch::new(frame_samples(dt, sr))
  mdct_forward_scratch(dt, sr, sr_dst, x, x_off, d, d_off, y, y_off, sc)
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
  let sc = MdctScratch::new(frame_samples(dt, sr))
  mdct_inverse_scratch(dt, sr, sr_src, x, x_off, d, d_off, y, y_off, sc)
}

///|
test "mixed-radix FFT matches naive O(N^2) DFT across all LC3 transform lengths" {
  let pi = 3.14159265358979323846
  let sizes : FixedArray[Int32] = [
    10, 20, 30, 40, 60, 80, 90, 120, 160, 180, 240,
  ]
  for n in sizes {
    let x_re : FixedArray[Double] = FixedArray::make(n, 0.0)
    let x_im : FixedArray[Double] = FixedArray::make(n, 0.0)
    let orig_re : FixedArray[Double] = FixedArray::make(n, 0.0)
    let orig_im : FixedArray[Double] = FixedArray::make(n, 0.0)
    for k = 0; k < n; k = k + 1 {
      let vr = ((k * 7 + 3) % 19 - 9).to_double() * 0.25
      let vi = ((k * 11 + 5) % 17 - 8).to_double() * 0.25
      x_re[k] = vr
      x_im[k] = vi
      orig_re[k] = vr
      orig_im[k] = vi
    }
    let buf_re : FixedArray[Double] = FixedArray::make(n, 0.0)
    let buf_im : FixedArray[Double] = FixedArray::make(n, 0.0)
    let in_buf = lc3_fft(n, x_re, x_im, buf_re, buf_im)
    let out_re = if in_buf { buf_re } else { x_re }
    let out_im = if in_buf { buf_im } else { x_im }
    // Verify 4 evenly spaced DFT bins against exact O(N) formula
    for probe = 0; probe < 4; probe = probe + 1 {
      let k = probe * n / 4
      let mut ref_re = 0.0
      let mut ref_im = 0.0
      for j = 0; j < n; j = j + 1 {
        let angle = -2.0 * pi * (k * j).to_double() / n.to_double()
        let c = @math.cos(angle)
        let s = @math.sin(angle)
        ref_re += orig_re[j] * c - orig_im[j] * s
        ref_im += orig_re[j] * s + orig_im[j] * c
      }
      assert_true((out_re[k] - ref_re).abs() < 1.0e-4)
      assert_true((out_im[k] - ref_im).abs() < 1.0e-4)
    }
  }
}

///|
test "mdct_inverse produces finite time-domain output and preserves zero input" {
  let ns = frame_samples(Dt10m, Sr16k)
  let nd = mdct_delay_samples(Dt10m, Sr16k)
  let x : FixedArray[Double] = FixedArray::make(ns, 0.0)
  let d : FixedArray[Double] = FixedArray::make(nd, 0.0)
  let y : FixedArray[Double] = FixedArray::make(ns, 0.0)
  mdct_inverse(Dt10m, Sr16k, Sr16k, x, 0, d, 0, y, 0)
  for i = 0; i < ns; i = i + 1 {
    assert_eq(y[i], 0.0)
  }
  // Feed an impulse at bin 4 and verify non-zero overlap-add across 2 consecutive frames
  x[4] = 1000.0
  mdct_inverse(Dt10m, Sr16k, Sr16k, x, 0, d, 0, y, 0)
  let mut e1 = 0.0
  for i = 0; i < ns; i = i + 1 {
    e1 += y[i] * y[i]
  }
  assert_true(e1 > 100.0)
  x[4] = 0.0
  mdct_inverse(Dt10m, Sr16k, Sr16k, x, 0, d, 0, y, 0)
  let mut e2 = 0.0
  for i = 0; i < ns; i = i + 1 {
    e2 += y[i] * y[i]
  }
  assert_true(e2 > 100.0)
}
