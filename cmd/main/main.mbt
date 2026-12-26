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
/// Runnable end-to-end CLI demonstration for `liyun6666/moon_bluetooth_lc3_codec`.
///
/// Covers full `0.2.7` LC3 / LC3plus (non-HR) encoding and decoding pipelines:
///   1. Decodes an embedded real `google/liblc3`-encoded 16 kHz / 10 ms / 32 kbps `.lc3` stream.
///   2. Generates a 16 kHz / 10 ms harmonic signal, transcodes WAV -> `.lc3` -> WAV via
///      `Lc3File::from_wav` and `Lc3File::decode_to_wav`, and reports compression ratio and SNR.
///   3. Simulates packet loss (dropping 2 consecutive frames) to verify PLC concealment and recovery.
///   4. Runs 2-channel stereo 5 ms (LC3plus non-HR) `MultiChannelEncoder` / `MultiChannelDecoder`
///      with `decode_plc_block_s16` multi-channel packet loss concealment.
///   5. Transcodes a 24-bit PCM WAV (`encode_wav_s24`) through `Lc3File::from_wav` into both
///      24-bit PCM WAV (`decode_to_wav_s24`) and 32-bit IEEE float WAV (`decode_to_wav_f32`).

///|
fn bytes_from_ints(arr : FixedArray[Int32]) -> Bytes {
  Bytes::makei(arr.length(), fn(i) { arr[i].to_byte() })
}

///|
fn compute_rms(pcm : FixedArray[Int32]) -> Int32 {
  let mut energy = 0.0
  for i = 0; i < pcm.length(); i = i + 1 {
    let v = pcm[i].to_double()
    energy += v * v
  }
  (energy / pcm.length().to_double()).sqrt().to_int()
}

///|
fn compute_snr_db(
  orig : FixedArray[Int32],
  decoded : FixedArray[Int32],
) -> Double {
  let mut sig_e = 0.0
  let mut err_e = 0.0
  for i = 0; i < orig.length(); i = i + 1 {
    let r = orig[i].to_double()
    let d = r - decoded[i].to_double()
    sig_e += r * r
    err_e += d * d
  }
  if err_e == 0.0 {
    999.0
  } else {
    4.34294481903251827651 * @math.ln(sig_e / err_e)
  }
}

///|
fn fmt_2dp(v : Double) -> String {
  let neg = v < 0.0
  let av = if neg { -v } else { v }
  let scaled = (av * 100.0 + 0.5).to_int()
  let whole = scaled / 100
  let frac = scaled % 100
  let sign = if neg { "-" } else { "" }
  let pad = if frac < 10 { "0" } else { "" }
  "\{sign}\{whole}.\{pad}\{frac}"
}

///|
fn main {
  // 1. Decode embedded real google/liblc3 `elc3` bitstream (16 kHz, 10 ms, 32 kbps mono)
  let sample_lc3 = bytes_from_ints([
    28, 204, 18, 0, 160, 0, 64, 1, 1, 0, 232, 3, 0, 0, 192, 3, 0, 0, 40, 0, 9, 143,
    228, 64, 169, 179, 197, 60, 231, 215, 21, 177, 48, 136, 34, 138, 232, 219, 241,
    241, 106, 62, 168, 142, 169, 123, 90, 170, 28, 57, 76, 83, 52, 57, 182, 86, 104,
    195, 170, 95, 40, 0, 7, 58, 32, 108, 52, 155, 45, 55, 34, 248, 124, 24, 59, 99,
    49, 74, 235, 206, 149, 34, 77, 161, 16, 100, 216, 217, 127, 138, 57, 78, 248,
    234, 97, 196, 223, 164, 199, 199, 186, 159, 40, 0, 33, 21, 12, 58, 136, 171,
    210, 161, 93, 104, 189, 26, 180, 161, 108, 38, 43, 106, 114, 41, 172, 209, 192,
    191, 240, 0, 2, 114, 21, 220, 35, 162, 96, 62, 98, 111, 233, 173, 160, 157, 40,
    0, 120, 63, 28, 67, 168, 215, 223, 37, 77, 167, 167, 244, 52, 29, 235, 161, 160,
    203, 64, 7, 190, 188, 10, 159, 119, 220, 246, 210, 165, 8, 40, 250, 80, 25, 224,
    242, 65, 173, 134, 70, 40, 0, 171, 14, 88, 1, 65, 139, 179, 194, 240, 215, 240,
    67, 62, 137, 12, 96, 85, 104, 49, 95, 100, 216, 35, 253, 185, 36, 195, 70, 101,
    244, 197, 122, 112, 48, 109, 123, 1, 173, 126, 68, 40, 0, 97, 225, 167, 42, 190,
    182, 48, 51, 242, 154, 101, 132, 128, 217, 32, 58, 250, 162, 157, 46, 221, 65,
    79, 159, 83, 103, 173, 132, 185, 198, 103, 178, 112, 24, 215, 110, 65, 221, 134,
    68, 40, 0, 38, 235, 150, 195, 92, 163, 239, 122, 198, 204, 242, 91, 92, 172,
    185, 43, 27, 189, 172, 149, 83, 184, 74, 174, 22, 170, 65, 88, 170, 27, 9, 105,
    73, 141, 3, 250, 35, 67, 132, 81,
  ])
  try {
    let ref_lc3 = @lc3.Lc3File::parse(sample_lc3)
    let hdr = ref_lc3.header
    let (ref_pcm, ref_hz, ref_plc) = ref_lc3.decode_pcm_s16()
    let ref_wav = ref_lc3.decode_to_wav()
    println("================================================================")
    println("  moon_bluetooth_lc3_codec 0.2.8 — End-to-End LC3 Codec Suite")
    println("================================================================")
    println(
      "[1] google/liblc3 stream decode  : \{hdr.sample_rate.to_hz()} Hz | \{hdr.frame_duration.to_us()} us | \{hdr.bitrate} bps | \{ref_lc3.frames.length()} frames",
    )
    println(
      "    -> \{ref_pcm.length()} samples @ \{ref_hz} Hz | PLC=\{ref_plc} | RMS=\{compute_rms(ref_pcm)} | WAV=\{ref_wav.length()} B",
    )
    // 2. Full pure-MoonBit encode -> .lc3 -> parse -> decode -> WAV roundtrip
    let pi = 3.14159265358979323846
    let n_samples = 1600 // 100 ms @ 16 kHz (10 frames)
    let orig_pcm : FixedArray[Int32] = FixedArray::make(n_samples, 0)
    for i = 0; i < n_samples; i = i + 1 {
      let t = i.to_double() / 16000.0
      let freq = 280.0 + 1800.0 * t * 4.0
      let s = 11000.0 * @math.sin(2.0 * pi * freq * t) +
        5500.0 * @math.sin(2.0 * pi * 740.0 * t) +
        3000.0 * @math.cos(2.0 * pi * 2150.0 * t)
      orig_pcm[i] = @lc3.sat16(s.to_int())
    }
    let orig_wav = @lc3.encode_wav_s16(orig_pcm, 16000, 1)
    let enc_file = @lc3.Lc3File::from_wav(orig_wav, Dt10m, 32000)
    let lc3_bin = enc_file.to_bytes()
    let parsed = @lc3.Lc3File::parse(lc3_bin)
    let (rt_pcm, rt_hz, rt_plc) = parsed.decode_pcm_s16()
    let rt_wav = parsed.decode_to_wav()
    let snr = compute_snr_db(orig_pcm, rt_pcm)
    let raw_bytes = n_samples * 2
    let ratio = raw_bytes.to_double() / lc3_bin.length().to_double()
    println(
      "[2] pure-MoonBit WAV<->.lc3      : \{n_samples} samples @ \{rt_hz} Hz | 32000 bps | 10 ms",
    )
    println(
      "    -> PCM \{raw_bytes} B -> LC3 \{lc3_bin.length()} B (\{fmt_2dp(ratio)}x) -> WAV \{rt_wav.length()} B | PLC=\{rt_plc} | SNR=\{fmt_2dp(snr)} dB",
    )
    // 3. Simulate 2 consecutive lost frames and verify PLC concealment & clean recovery
    let dec = @lc3.Decoder::new(Dt10m, Sr16k)
    let frame_buf : FixedArray[Int32] = FixedArray::make(dec.frame_samples(), 0)
    let mut ok_cnt = 0
    let mut plc_cnt = 0
    for f = 0; f < parsed.frames.length(); f = f + 1 {
      let st = if f == 3 || f == 4 {
        dec.decode_plc_s16(frame_buf)
      } else {
        dec.decode_s16(parsed.frames[f], frame_buf)
      }
      if st == Ok {
        ok_cnt += 1
      } else {
        plc_cnt += 1
      }
    }
    println(
      "[3] single-channel PLC recovery  : dropped frames [3, 4] | decoded=\{ok_cnt} | concealed=\{plc_cnt}",
    )
    // 4. Stereo 5 ms (LC3plus non-HR) MultiChannelEncoder / MultiChannelDecoder + block PLC
    let menc = @lc3.MultiChannelEncoder::new(Dt5m, Sr48k, 2)
    let mdec = @lc3.MultiChannelDecoder::new(Dt5m, Sr48k, 2)
    let mns = menc.frame_samples()
    let blk_bytes = @lc3.frame_block_bytes(Dt5m, 2, 192000)
    let st_in : FixedArray[Int32] = FixedArray::makei(mns * 2, fn(i) {
      let t = (i / 2).to_double() / 48000.0
      let f_hz = if i % 2 == 0 { 440.0 } else { 660.0 }
      @lc3.sat16((10000.0 * @math.sin(2.0 * pi * f_hz * t)).to_int())
    })
    let st_out : FixedArray[Int32] = FixedArray::make(mns * 2, 0)
    let mut mc_plc = 0
    for f = 0; f < 6; f = f + 1 {
      let blk = menc.encode_block_s16(st_in, blk_bytes)
      mc_plc += if f == 3 {
        mdec.decode_plc_block_s16(st_out)
      } else {
        mdec.decode_block_s16(blk, st_out)
      }
    }
    println(
      "[4] stereo LC3plus 5 ms + PLC    : 48000 Hz | 192000 bps | 6 blocks (\{blk_bytes} B/blk) | concealed_ch=\{mc_plc}",
    )
    // 5. 24-bit PCM WAV -> Lc3File::from_wav -> 24-bit WAV & 32-bit IEEE float WAV
    let s24_in : FixedArray[Int32] = FixedArray::makei(480, fn(i) {
      let t = i.to_double() / 24000.0
      @lc3.sat24((3200000.0 * @math.sin(2.0 * pi * 520.0 * t)).to_int())
    })
    let wav24_in = @lc3.encode_wav_s24(s24_in, 24000, 1)
    let lc3_24 = @lc3.Lc3File::from_wav(wav24_in, Dt10m, 48000)
    let wav24_out = lc3_24.decode_to_wav_s24()
    let wavf32_out = lc3_24.decode_to_wav_f32()
    println(
      "[5] 24-bit & IEEE float32 WAV    : in_s24=\{wav24_in.length()} B -> lc3=\{lc3_24.to_bytes().length()} B -> out_s24=\{wav24_out.length()} B | out_f32=\{wavf32_out.length()} B",
    )
    println("================================================================")
  } catch {
    e => println("Error: \{@debug.to_string(e)}")
  }
}
