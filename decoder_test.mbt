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

///|
test "Decoder rejects invalid upsampling and invalid frame byte sizes" {
  let bad_up = Ok(
    @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr48k, sr_pcm=Sr16k),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_up is Err(_))
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  assert_eq(dec.frame_samples(), 160)
  assert_eq(dec.delay_samples(), 40)
  let pcm : FixedArray[Int32] = FixedArray::make(160, 0)
  let too_short = Ok(dec.decode_s16(Bytes::make(10, b'\x00'), pcm)) catch {
    e => Err(e)
  }
  assert_true(too_short is Err(_))
}

///|
test "Decoder invokes PLC cleanly on missing or corrupted frames" {
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let pcm : FixedArray[Int32] = FixedArray::make(160, 0)
  let st_plc = dec.decode_plc_s16(pcm)
  assert_eq(st_plc, PlcConcealed)
  // All-0xFF triggers invalid SNS mux_code and falls back to PLC cleanly
  let st_bad = dec.decode_s16(Bytes::make(40, b'\xFF'), pcm)
  assert_eq(st_bad, PlcConcealed)
}

///|
fn test_bytes(arr : FixedArray[Int32]) -> Bytes {
  Bytes::makei(arr.length(), fn(i) { arr[i].to_byte() })
}

///|
/// Three consecutive real 16 kHz / 10 ms / 32 kbps LC3 frames encoded by google/liblc3 `elc3`.
fn sample_16k_frames() -> FixedArray[Bytes] {
  [
    test_bytes([
      9, 143, 228, 64, 169, 179, 197, 60, 231, 215, 21, 177, 48, 136, 34, 138, 232,
      219, 241, 241, 106, 62, 168, 142, 169, 123, 90, 170, 28, 57, 76, 83, 52, 57,
      182, 86, 104, 195, 170, 95,
    ]),
    test_bytes([
      7, 58, 32, 108, 52, 155, 45, 55, 34, 248, 124, 24, 59, 99, 49, 74, 235, 206,
      149, 34, 77, 161, 16, 100, 216, 217, 127, 138, 57, 78, 248, 234, 97, 196, 223,
      164, 199, 199, 186, 159,
    ]),
    test_bytes([
      33, 21, 12, 58, 136, 171, 210, 161, 93, 104, 189, 26, 180, 161, 108, 38, 43,
      106, 114, 41, 172, 209, 192, 191, 240, 0, 2, 114, 21, 220, 35, 162, 96, 62,
      98, 111, 233, 173, 160, 157,
    ]),
  ]
}

///|
test "Decoder S16, S24, and Float64 outputs agree within 1 LSB across real frames and PLC" {
  let frames = sample_16k_frames()
  let dec16 = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let dec24 = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let decf = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns = dec16.frame_samples()
  let out16 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let out24 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let outf : FixedArray[Double] = FixedArray::make(ns, 0.0)
  let mut max_abs_s16 = 0
  for f = 0; f < frames.length(); f = f + 1 {
    assert_eq(dec16.decode_s16(frames[f], out16), Ok)
    assert_eq(dec24.decode_s24(frames[f], out24), Ok)
    assert_eq(decf.decode_f64(frames[f], outf), Ok)
    for i = 0; i < ns; i = i + 1 {
      let s16 = out16[i]
      let s24 = out24[i]
      let sf = outf[i]
      if s16.abs() > max_abs_s16 {
        max_abs_s16 = s16.abs()
      }
      assert_true(s24 >= -8388608 && s24 <= 8388607)
      assert_true(sf >= -1.0 && sf <= 1.0)
      let from24 = (s24.to_double() / 256.0).round().to_int()
      assert_true((from24 - s16).abs() <= 1)
      let fromf = (sf * 32768.0).round().to_int()
      assert_true((fromf - s16).abs() <= 1)
    }
  }
  assert_true(max_abs_s16 > 5000)
  // Verify PLC outputs also agree between S16 and Float64
  assert_eq(dec16.decode_plc_s16(out16), PlcConcealed)
  assert_eq(decf.decode_plc_f64(outf), PlcConcealed)
  for i = 0; i < ns; i = i + 1 {
    assert_true(outf[i] >= -1.0 && outf[i] <= 1.0)
    let fromf = (outf[i] * 32768.0).round().to_int()
    assert_true((fromf - out16[i]).abs() <= 1)
  }
}

///|
test "Decoder offset and stride write interleaved slots without clobbering neighbors" {
  let frames = sample_16k_frames()
  let dec_plain = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let dec_strided = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns = dec_plain.frame_samples()
  let mono : FixedArray[Int32] = FixedArray::make(ns, 0)
  let sentinel = 23130
  let interleaved : FixedArray[Int32] = FixedArray::make(ns * 2, sentinel)
  assert_eq(dec_plain.decode_s16(frames[0], mono), Ok)
  assert_eq(
    dec_strided.decode_s16(frames[0], interleaved, offset=1, stride=2),
    Ok,
  )
  for i = 0; i < ns; i = i + 1 {
    assert_eq(interleaved[i * 2], sentinel)
    assert_eq(interleaved[i * 2 + 1], mono[i])
  }
}

///|
test "MultiChannelDecoder validates channel bounds and isolates per-channel state" {
  let bad_zero = Ok(
    @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt10m, Sr16k, 0),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_zero is Err(InvalidChannelCount(0)))
  let bad_many = Ok(
    @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt10m, Sr16k, 9),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_many is Err(InvalidChannelCount(9)))
  let frames = sample_16k_frames()
  let mc = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt10m, Sr16k, 2)
  assert_eq(mc.channels(), 2)
  let dec_l = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let dec_r = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns = mc.frame_samples()
  // Build a 2-channel concatenated block: ch0 = frames[0], ch1 = frames[1]
  let block = Bytes::makei(80, fn(i) {
    if i < 40 {
      frames[0][i]
    } else {
      frames[1][i - 40]
    }
  })
  let out_mc : FixedArray[Int32] = FixedArray::make(ns * 2, 0)
  let out_l : FixedArray[Int32] = FixedArray::make(ns, 0)
  let out_r : FixedArray[Int32] = FixedArray::make(ns, 0)
  let plc_cnt = mc.decode_block_s16(block, out_mc)
  assert_eq(plc_cnt, 0)
  assert_eq(dec_l.decode_s16(frames[0], out_l), Ok)
  assert_eq(dec_r.decode_s16(frames[1], out_r), Ok)
  for i = 0; i < ns; i = i + 1 {
    assert_eq(out_mc[i * 2], out_l[i])
    assert_eq(out_mc[i * 2 + 1], out_r[i])
  }
  // Mixed-health block: ch0 valid (frames[2]), ch1 corrupted (all 0xFF) -> exactly 1 PLC
  let mixed = Bytes::makei(80, fn(i) {
    if i < 40 {
      frames[2][i]
    } else {
      b'\xFF'
    }
  })
  let plc_mixed = mc.decode_block_s16(mixed, out_mc)
  assert_eq(plc_mixed, 1)
  assert_eq(dec_l.decode_s16(frames[2], out_l), Ok)
  for i = 0; i < ns; i = i + 1 {
    assert_eq(out_mc[i * 2], out_l[i])
  }
}
