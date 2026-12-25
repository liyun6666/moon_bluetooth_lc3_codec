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
test "PLC attenuates progressively across consecutive lost frames and resets on good frame" {
  let plc = PlcState::new()
  let src : FixedArray[Double] = FixedArray::make(80, 100.0)
  let out : FixedArray[Double] = FixedArray::make(80, 0.0)
  // Frames 1..3 keep alpha = 1.0, frame 4 drops to 0.9, frame 8 drops by 0.85
  plc.synthesize(Dt10m, Sr8k, src, 0, out, 0)
  assert_true((out[0].abs() - 100.0).abs() < 1.0e-9)
  plc.synthesize(Dt10m, Sr8k, src, 0, out, 0)
  plc.synthesize(Dt10m, Sr8k, src, 0, out, 0)
  plc.synthesize(Dt10m, Sr8k, src, 0, out, 0)
  assert_true((out[0].abs() - 90.0).abs() < 1.0e-9)
  // Good frame resets alpha to 1.0 and count to 1
  plc.suspend()
  plc.synthesize(Dt10m, Sr8k, src, 0, out, 0)
  assert_true((out[0].abs() - 100.0).abs() < 1.0e-9)
}

///|
test "LTPF synthesis activates, fades smoothly, and deactivates without NaN" {
  let sr = Sr16k
  let dt = Dt10m
  let ns = frame_samples(dt, sr)
  let nh = history_samples(dt, sr)
  let buf : FixedArray[Double] = FixedArray::make(nh + ns, 0.0)
  for i = 0; i < nh + ns; i = i + 1 {
    buf[i] = @math.sin(i.to_double() * 0.1) * 1000.0
  }
  let ltpf = LtpfSynthesis::new()
  let data : LtpfData = { active: true, pitch_index: 120, }
  ltpf_synthesize(dt, sr, 40, ltpf, Some(data), buf, 0, nh)
  assert_true(ltpf.active)
  for i = nh; i < nh + ns; i = i + 1 {
    assert_true(buf[i].abs() < 1.0e6)
  }
  ltpf_synthesize(dt, sr, 40, ltpf, None, buf, 0, nh)
  assert_false(ltpf.active)
}
