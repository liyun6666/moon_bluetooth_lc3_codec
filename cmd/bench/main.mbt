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
/// Reproducible codec throughput benchmark executable for
/// `liyun6666/moon_bluetooth_lc3_codec`.
///
/// Runs `Encoder` and `Decoder` on 6 standard Bluetooth LE Audio LC3 profiles
/// (200 frames each = 2.0 s @ 10 ms / 1.5 s @ 7.5 ms). Can be executed directly
/// via `moon run cmd/bench` or timed externally across `native`, `js`, and
/// `wasm-gc` targets with zero C/FFI dependencies.

///|
fn bench_signal(n_samples : Int32, sr_hz : Int32) -> FixedArray[Int32] {
  let pi = 3.14159265358979323846
  let pcm : FixedArray[Int32] = FixedArray::make(n_samples, 0)
  let sr_f = sr_hz.to_double()
  for i = 0; i < n_samples; i = i + 1 {
    let t = i.to_double() / sr_f
    let v = 11000.0 * @math.sin(2.0 * pi * (320.0 + 1200.0 * t) * t) +
      5000.0 * @math.sin(2.0 * pi * 940.0 * t) +
      2500.0 * @math.cos(2.0 * pi * 2600.0 * t)
    pcm[i] = @lc3.sat16(v.to_int())
  }
  pcm
}

///|
fn run_profile(
  label : String,
  dt : @lc3.FrameDuration,
  sr : @lc3.SampleRate,
  bitrate : Int32,
  channels : Int32,
  nframes : Int32,
) -> Int32 raise @lc3.Lc3Error {
  let ns = @lc3.frame_samples(dt, sr)
  let block_bytes = @lc3.frame_block_bytes(dt, channels, bitrate)
  let pcm = bench_signal(ns * channels, sr.to_hz())
  let out : FixedArray[Int32] = FixedArray::make(ns * channels, 0)
  let enc = @lc3.MultiChannelEncoder::new(dt, sr, channels)
  let dec = @lc3.MultiChannelDecoder::new(dt, sr, channels)
  let mut checksum = 0
  for _f = 0; _f < nframes; _f = _f + 1 {
    let block = enc.encode_block_s16(pcm, block_bytes)
    let plc = dec.decode_block_s16(block, out)
    checksum += plc + block[0].to_int() + out[0]
  }
  println(
    "  \{label}: \{nframes} frames (\{block_bytes} B/block), checksum=\{checksum}",
  )
  checksum
}

///|
fn main {
  let nframes = 200
  println(
    "moon_bluetooth_lc3_codec 0.3.1 benchmark (\{nframes} frames/profile)",
  )
  try {
    let mut total = 0
    total += run_profile("sr8k_10m_24k_mono", Dt10m, Sr8k, 24000, 1, nframes)
    total += run_profile("sr16k_10m_32k_mono", Dt10m, Sr16k, 32000, 1, nframes)
    total += run_profile("sr16k_7m5_32k_mono", Dt7m5, Sr16k, 32000, 1, nframes)
    total += run_profile("sr32k_10m_64k_mono", Dt10m, Sr32k, 64000, 1, nframes)
    total += run_profile("sr48k_10m_96k_mono", Dt10m, Sr48k, 96000, 1, nframes)
    total += run_profile(
      "sr48k_10m_160k_stereo",
      Dt10m,
      Sr48k,
      160000,
      2,
      nframes,
    )
    println("  done, total_checksum=\{total}")
  } catch {
    e => println("Error: \{@debug.to_string(e)}")
  }
}
