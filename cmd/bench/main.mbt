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
/// with 200 frames per profile by default. Timings exclude codec setup.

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
fn measure(
  dt : @lc3.FrameDuration,
  sr : @lc3.SampleRate,
  channels : Int32,
  block_bytes : Int32,
  pcm : FixedArray[Int32],
  nframes : Int32,
) -> (Double, Double, Int32) raise @lc3.Lc3Error {
  let out = FixedArray::make(pcm.length(), 0)
  let blocks = FixedArray::make(nframes, b"")
  let enc = @lc3.MultiChannelEncoder::new(dt, sr, channels)
  let dec = @lc3.MultiChannelDecoder::new(dt, sr, channels)
  let mut checksum = 0
  let enc_start = @timer.monotonic_clock_start()
  for i in 0..<nframes {
    blocks[i] = enc.encode_block_s16(pcm, block_bytes)
    checksum += blocks[i][0].to_int()
  }
  let enc_us = @timer.monotonic_clock_end(enc_start)
  let dec_start = @timer.monotonic_clock_start()
  for block in blocks {
    if dec.decode_block_s16(block, out) != 0 {
      abort("unexpected PLC on benchmark data")
    }
    checksum += out[0]
  }
  (enc_us, @timer.monotonic_clock_end(dec_start), checksum)
}

///|
fn fixed(value : Double, digits : Int32) -> String {
  let scale = @math.pow(10.0, digits.to_double())
  let n = (value * scale + 0.5).to_int64()
  let whole = n / scale.to_int64()
  let frac = (n % scale.to_int64()).to_string().pad_start(digits, '0')
  "\{whole}.\{frac}"
}

///|
fn timing(us : Double, audio_us : Double) -> String {
  if us <= 0.0 {
    abort("elapsed time below clock resolution")
  }
  "\{fixed(us / 1000.0, 3)} ms RTF=\{fixed(us / audio_us, 6)} \{fixed(audio_us / us, 1)}x RT"
}

///|
test "timing reports milliseconds, RTF and its reciprocal" {
  assert_eq(timing(1250.0, 1000000.0), "1.250 ms RTF=0.001250 800.0x RT")
  assert_eq(timing(15000.0, 7500.0), "15.000 ms RTF=2.000000 0.5x RT")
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
  let block_bytes = @lc3.frame_block_bytes(dt, channels, bitrate)
  let pcm = bench_signal(@lc3.frame_samples(dt, sr) * channels, sr.to_hz())
  ignore(measure(dt, sr, channels, block_bytes, pcm, 20))
  let enc_times : Array[Double] = []
  let dec_times : Array[Double] = []
  let mut checksum = 0
  for trial in 0..<5 {
    let (enc, dec, sum) = measure(dt, sr, channels, block_bytes, pcm, nframes)
    if trial > 0 && sum != checksum {
      abort("non-deterministic checksum for \{label}")
    }
    checksum = sum
    enc_times.push(enc)
    dec_times.push(dec)
  }
  enc_times.sort()
  dec_times.sort()
  let audio_us = dt.to_us().to_double() * nframes.to_double()
  println(
    "  \{label} | enc \{timing(enc_times[2], audio_us)} | dec \{timing(dec_times[2], audio_us)} | checksum=\{checksum}",
  )
  checksum
}

///|
#cfg(target="js")
let arg_start = 2 // Node.js includes both the runtime and the script path.

///|
#cfg(not(target="js"))
let arg_start = 1

///|
fn main {
  let args = @env.args()
  let nframes = match args[arg_start:] {
    [] => 200
    [value] => @string.parse_int(value) catch { _ => 0 }
    _ => 0
  }
  if nframes < 100 || nframes > 10000 {
    println(
      "Usage: moon run cmd/bench --release -- [frames per profile: 100..10000]",
    )
    @env.exit(2)
  }
  println(
    "LC3 benchmark (\{nframes} frames/profile, 20 warmup, median of 5, RTF=time/audio)",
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
    e => {
      println("Error: \{@debug.to_string(e)}")
      @env.exit(1)
    }
  }
}
