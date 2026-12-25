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
test "mdct_forward and mdct_inverse satisfy TDAC perfect reconstruction" {
  let configs : FixedArray[(FrameDuration, SampleRate)] = [
    (Dt10m, Sr8k),
    (Dt10m, Sr16k),
    (Dt7m5, Sr16k),
    (Dt10m, Sr24k),
    (Dt10m, Sr32k),
    (Dt10m, Sr48k),
    (Dt7m5, Sr48k),
    (Dt5m, Sr48k),
    (Dt2m5, Sr48k),
  ]
  let pi = 3.14159265358979323846
  for cfg in configs {
    let dt = cfg.0
    let sr = cfg.1
    let ns = frame_samples(dt, sr)
    let nd = mdct_delay_samples(dt, sr)
    let delay = delay_samples(dt, sr)
    let nframes = 8
    let total = nframes * ns
    let src : FixedArray[Double] = FixedArray::make(total, 0.0)
    for i = 0; i < total; i = i + 1 {
      src[i] = 12000.0 *
        @math.sin(2.0 * pi * 440.0 * i.to_double() / sr.to_hz().to_double()) +
        5000.0 *
        @math.cos(2.0 * pi * 1730.0 * i.to_double() / sr.to_hz().to_double())
    }
    let d_enc : FixedArray[Double] = FixedArray::make(nd, 0.0)
    let d_dec : FixedArray[Double] = FixedArray::make(nd, 0.0)
    let spec : FixedArray[Double] = FixedArray::make(ns, 0.0)
    let out : FixedArray[Double] = FixedArray::make(total, 0.0)
    let y : FixedArray[Double] = FixedArray::make(ns, 0.0)
    for f = 0; f < nframes; f = f + 1 {
      mdct_forward(dt, sr, sr, src, f * ns, d_enc, 0, spec, 0)
      mdct_inverse(dt, sr, sr, spec, 0, d_dec, 0, y, 0)
      for i = 0; i < ns; i = i + 1 {
        out[f * ns + i] = y[i]
      }
    }
    let mut max_err = 0.0
    for i = delay + ns; i < total - ns; i = i + 1 {
      let err = (out[i] - src[i - delay]).abs()
      if err > max_err {
        max_err = err
      }
    }
    assert_true(max_err < 1.0)
  }
}

///|
test "attdet detects sharp transients at 48 kHz and stays quiet on steady tone" {
  let state = AttDetState::new()
  let ns = frame_samples(Dt10m, Sr48k)
  let buf : FixedArray[Int32] = FixedArray::make(ns + 16, 0)
  // Low-energy silence / steady frames -> no attack
  assert_true(!attdet_run(Dt10m, Sr48k, 120, state, buf, 16))
  // Disabled below 32 kHz or low bitrate
  assert_true(!attdet_run(Dt10m, Sr16k, 120, state, buf, 16))
  assert_true(!attdet_run(Dt10m, Sr48k, 40, state, buf, 16))
  // Inject a sudden high-frequency impulse burst mid-frame
  for i = 200; i < 320; i = i + 1 {
    buf[16 + i] = if i % 2 == 0 { 28000 } else { -28000 }
  }
  assert_true(attdet_run(Dt10m, Sr48k, 120, state, buf, 16))
}

///|
test "energy_compute and bwdet_run classify narrowband vs wideband spectra" {
  let nb_spec : FixedArray[Double] = FixedArray::make(400, 0.0)
  for i = 0; i < 80; i = i + 1 {
    nb_spec[i] = 100.0
  }
  let e_nb : FixedArray[Double] = FixedArray::make(LC3_MAX_BANDS, 0.0)
  let nn_nb = energy_compute(Dt10m, Sr48k, nb_spec, 0, e_nb)
  assert_true(!nn_nb)
  assert_eq(bwdet_run(Dt10m, Sr48k, e_nb), Nb)
  // Fullband uniform spectrum -> Fb
  let fb_spec : FixedArray[Double] = FixedArray::make(400, 50.0)
  let e_fb : FixedArray[Double] = FixedArray::make(LC3_MAX_BANDS, 0.0)
  let _ = energy_compute(Dt10m, Sr48k, fb_spec, 0, e_fb)
  assert_eq(bwdet_run(Dt10m, Sr48k, e_fb), Fb)
  // High near-Nyquist energy triggers nn_flag
  let nyq_spec : FixedArray[Double] = FixedArray::make(400, 0.0)
  for i = 380; i < 400; i = i + 1 {
    nyq_spec[i] = 500.0
  }
  let e_nyq : FixedArray[Double] = FixedArray::make(LC3_MAX_BANDS, 0.0)
  assert_true(energy_compute(Dt10m, Sr48k, nyq_spec, 0, e_nyq))
}
