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
test "frame_samples matches Bluetooth SIG LC3 specification" {
  // 10 ms frames
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt10m, Sr8k), 80)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt10m, Sr16k), 160)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt10m, Sr24k), 240)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt10m, Sr32k), 320)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt10m, Sr48k), 480)
  // 7.5 ms frames
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt7m5, Sr8k), 60)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt7m5, Sr16k), 120)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt7m5, Sr24k), 180)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt7m5, Sr32k), 240)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt7m5, Sr48k), 360)
  // LC3plus 5 ms / 2.5 ms
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt5m, Sr48k), 240)
  assert_eq(@moon_bluetooth_lc3_codec.frame_samples(Dt2m5, Sr48k), 120)
}

///|
test "encoded_bins caps 48 kHz at 20 kHz" {
  assert_eq(@moon_bluetooth_lc3_codec.encoded_bins(Dt10m, Sr48k), 400)
  assert_eq(@moon_bluetooth_lc3_codec.encoded_bins(Dt7m5, Sr48k), 300)
  assert_eq(@moon_bluetooth_lc3_codec.encoded_bins(Dt10m, Sr32k), 320)
  assert_eq(@moon_bluetooth_lc3_codec.encoded_bins(Dt7m5, Sr16k), 120)
}

///|
test "delay_samples matches liblc3 algorithmic delay" {
  // 10 ms: 2.5 ms delay
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt10m, Sr8k), 20)
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt10m, Sr16k), 40)
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt10m, Sr48k), 120)
  // 7.5 ms: 4 ms delay
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt7m5, Sr8k), 32)
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt7m5, Sr16k), 64)
  assert_eq(@moon_bluetooth_lc3_codec.delay_samples(Dt7m5, Sr48k), 192)
}

///|
test "frame_bytes and resolve_bitrate roundtrip" {
  assert_eq(@moon_bluetooth_lc3_codec.frame_bytes(Dt10m, 32000), 40)
  assert_eq(@moon_bluetooth_lc3_codec.frame_bytes(Dt10m, 64000), 80)
  assert_eq(@moon_bluetooth_lc3_codec.frame_bytes(Dt7m5, 32000), 30)
  assert_eq(@moon_bluetooth_lc3_codec.frame_bytes(Dt7m5, 64000), 60)
  assert_eq(@moon_bluetooth_lc3_codec.frame_block_bytes(Dt10m, 2, 128000), 160)
  assert_eq(@moon_bluetooth_lc3_codec.resolve_bitrate(Dt10m, 80), 64000)
  assert_eq(@moon_bluetooth_lc3_codec.resolve_bitrate(Dt7m5, 60), 64000)
}

///|
test "FrameDuration and SampleRate validation" {
  assert_eq(@moon_bluetooth_lc3_codec.FrameDuration::from_us(10000), Dt10m)
  assert_eq(@moon_bluetooth_lc3_codec.FrameDuration::from_us(7500), Dt7m5)
  assert_eq(@moon_bluetooth_lc3_codec.SampleRate::from_hz(48000), Sr48k)
  let bad_dt = Ok(@moon_bluetooth_lc3_codec.FrameDuration::from_us(1234)) catch {
    e => Err(e)
  }
  assert_true(bad_dt is Err(_))
  let bad_sr = Ok(@moon_bluetooth_lc3_codec.SampleRate::from_hz(44100)) catch {
    e => Err(e)
  }
  assert_true(bad_sr is Err(_))
}
