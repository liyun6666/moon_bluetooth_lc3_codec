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
/// Production command-line LC3 encoder, decoder, bitstream dissector, and
/// quality verification tool (`encode`, `decode`, `info`, `verify`, `demo`).

///|
fn bytes_from_ints(arr : FixedArray[Int32]) -> Bytes {
  Bytes::makei(arr.length(), fn(i) { arr[i].to_byte() })
}

///|
fn compute_rms(pcm : FixedArray[Int32]) -> Int32 {
  if pcm.length() == 0 {
    return 0
  }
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
  let n = if orig.length() < decoded.length() {
    orig.length()
  } else {
    decoded.length()
  }
  let mut sig_e = 0.0
  let mut err_e = 0.0
  for i = 0; i < n; i = i + 1 {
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
fn parse_uint_str(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0L
  for c in s {
    let code = c.to_int()
    if code < 48 || code > 57 {
      return None
    }
    acc = acc * 10L + (code - 48).to_int64()
    if acc > 2147483647L {
      return None
    }
  }
  Some(acc.to_int())
}

///|
fn parse_drop_spec(s : String) -> (Int32, Int32)? {
  let parts : Array[String] = []
  let mut cur = ""
  for c in s {
    if c == ':' {
      parts.push(cur)
      cur = ""
    } else {
      cur = cur + c.to_string()
    }
  }
  parts.push(cur)
  if parts.length() != 2 {
    return None
  }
  match (parse_uint_str(parts[0]), parse_uint_str(parts[1])) {
    (Some(a), Some(b)) => Some((a, b))
    _ => None
  }
}

///|
fn parse_dt_arg(s : String) -> @lc3.FrameDuration? {
  match s {
    "10" | "10.0" | "10000" => Some(Dt10m)
    "7.5" | "7500" => Some(Dt7m5)
    "5" | "5.0" | "5000" => Some(Dt5m)
    "2.5" | "2500" => Some(Dt2m5)
    _ => None
  }
}

///|
fn detect_input_wav_meta(
  wav_bytes : Bytes,
) -> (Int32, Int32, Int32, Int32) raise @lc3.Lc3Error {
  let r16 = Ok(@lc3.parse_wav_s16(wav_bytes)) catch { _ => Err(()) }
  match r16 {
    Ok(w) =>
      return (w.sample_rate, w.channels, w.samples.length() / w.channels, 16)
    Err(_) => ()
  }
  let r24 = Ok(@lc3.parse_wav_s24(wav_bytes)) catch { _ => Err(()) }
  match r24 {
    Ok(w) =>
      return (w.sample_rate, w.channels, w.samples.length() / w.channels, 24)
    Err(_) => ()
  }
  let rf = @lc3.parse_wav_f64(wav_bytes)
  (rf.sample_rate, rf.channels, rf.samples.length() / rf.channels, 32)
}

///|
fn read_wav_as_f64(
  wav_bytes : Bytes,
) -> (FixedArray[Double], Int32, Int32) raise @lc3.Lc3Error {
  let r16 = Ok(@lc3.parse_wav_s16(wav_bytes)) catch { _ => Err(()) }
  match r16 {
    Ok(w) => {
      let f = FixedArray::makei(w.samples.length(), fn(i) {
        w.samples[i].to_double() / 32768.0
      })
      return (f, w.sample_rate, w.channels)
    }
    Err(_) => ()
  }
  let r24 = Ok(@lc3.parse_wav_s24(wav_bytes)) catch { _ => Err(()) }
  match r24 {
    Ok(w) => {
      let f = FixedArray::makei(w.samples.length(), fn(i) {
        w.samples[i].to_double() / 8388608.0
      })
      return (f, w.sample_rate, w.channels)
    }
    Err(_) => ()
  }
  let rf = @lc3.parse_wav_f64(wav_bytes)
  (rf.samples, rf.sample_rate, rf.channels)
}

///|
fn print_usage() -> Unit {
  println(
    "moon_bluetooth_lc3_codec 0.3.4 — Bluetooth LE Audio LC3 CLI Toolkit",
  )
  println("")
  println("Usage:")
  println(
    "  lc3 encode <in.wav> <out.lc3> [-b <bps>] [-m <10|7.5|5|2.5>] [-r <hz>]",
  )
  println(
    "  lc3 decode <in.lc3> <out.wav> [-b <16|24|32>] [-r <hz>] [--drop <start:count>]",
  )
  println("  lc3 info   <in.lc3>")
  println("  lc3 verify <in.wav> [-b <bps>] [-m <10|7.5|5|2.5>] [-r <hz>]")
  println("  lc3 demo")
  println("")
  println("Options:")
  println(
    "  -b, --bitrate <bps>     Aggregate target bitrate in bps (encode/verify)",
  )
  println(
    "  -b, --bitdepth <bits>   Output WAV bit depth: 16, 24, or 32 (IEEE float) (decode)",
  )
  println(
    "  -m, --frame-ms <ms>     Frame duration: 10 (default), 7.5, 5, or 2.5",
  )
  println(
    "  -r, --srate <hz>        Coded LC3 rate (encode) or output WAV rate (decode)",
  )
  println(
    "      --drop <s:n>        Simulate burst packet loss of n frames starting at s",
  )
}

///|
fn cmd_encode(args : Array[String]) -> Int32 {
  if args.length() < 4 {
    println("Error: encode requires <input.wav> and <output.lc3>")
    print_usage()
    return 1
  }
  let in_path = args[2]
  let out_path = args[3]
  let mut bitrate_opt : Int32? = None
  let mut dt = @lc3.FrameDuration::Dt10m
  let mut sr_opt : @lc3.SampleRate? = None
  let mut i = 4
  while i < args.length() {
    let flag = args[i]
    if (flag == "-b" || flag == "--bitrate") && i + 1 < args.length() {
      match parse_uint_str(args[i + 1]) {
        Some(v) if v > 0 => bitrate_opt = Some(v)
        _ => {
          println("Error: invalid bitrate '\{args[i + 1]}'")
          return 1
        }
      }
      i += 2
    } else if (flag == "-m" || flag == "--frame-ms") && i + 1 < args.length() {
      match parse_dt_arg(args[i + 1]) {
        Some(d) => dt = d
        None => {
          println(
            "Error: invalid frame duration '\{args[i + 1]}' (expected 10, 7.5, 5, or 2.5)",
          )
          return 1
        }
      }
      i += 2
    } else if (flag == "-r" || flag == "--srate") && i + 1 < args.length() {
      let parsed_sr = match parse_uint_str(args[i + 1]) {
        Some(hz) => Ok(@lc3.SampleRate::from_hz(hz)) catch { _ => Err(()) }
        None => Err(())
      }
      match parsed_sr {
        Ok(s) => sr_opt = Some(s)
        Err(_) => {
          println(
            "Error: -r encoder rate must be 8000, 16000, 24000, 32000, or 48000",
          )
          return 1
        }
      }
      i += 2
    } else {
      println("Error: unrecognized or incomplete option '\{flag}'")
      return 1
    }
  }
  try {
    let wav_bytes = @fs.read_file_to_bytes(in_path)
    let (in_hz, ch, n_frames, bits) = detect_input_wav_meta(wav_bytes)
    let target_sr = match sr_opt {
      Some(s) => s
      None => @lc3.nearest_lc3_sample_rate(in_hz)
    }
    let bitrate = match bitrate_opt {
      Some(b) => b
      None =>
        if target_sr.to_hz() <= 16000 {
          32000 * ch
        } else if target_sr.to_hz() <= 24000 {
          48000 * ch
        } else {
          64000 * ch
        }
    }
    let t0 = @env.now()
    let lc3_file = @lc3.Lc3File::from_wav_auto(
      wav_bytes,
      dt,
      bitrate,
      sr=target_sr,
    )
    let out_bytes = lc3_file.to_bytes()
    let elapsed_ms = (@env.now() - t0).to_int()
    @fs.write_bytes_to_file(out_path, out_bytes)
    let dur_ms = n_frames.to_double() * 1000.0 / in_hz.to_double()
    let ratio = wav_bytes.length().to_double() / out_bytes.length().to_double()
    let resample_note = if in_hz == target_sr.to_hz() {
      "native"
    } else {
      "resampled \{in_hz} -> \{target_sr.to_hz()} Hz"
    }
    println(
      "Encoded \{in_path} (\{in_hz} Hz, \{bits}-bit, \{ch} ch, \{fmt_2dp(dur_ms)} ms) -> \{out_path}",
    )
    println(
      "  LC3 stream : \{target_sr.to_hz()} Hz (\{resample_note}) | \{dt.to_us()} us | \{lc3_file.header.bitrate} bps | \{lc3_file.frames.length()} frames",
    )
    println(
      "  Size       : \{wav_bytes.length()} B -> \{out_bytes.length()} B (\{fmt_2dp(ratio)}x) in \{elapsed_ms} ms",
    )
    0
  } catch {
    e => {
      println("Encode failed: \{@debug.to_string(e)}")
      1
    }
  }
}

///|
fn cmd_decode(args : Array[String]) -> Int32 {
  if args.length() < 4 {
    println("Error: decode requires <input.lc3> and <output.wav>")
    print_usage()
    return 1
  }
  let in_path = args[2]
  let out_path = args[3]
  let mut bit_depth = 16
  let mut out_hz_opt : Int32? = None
  let mut drop_start = 0
  let mut drop_count = 0
  let mut i = 4
  while i < args.length() {
    let flag = args[i]
    if (flag == "-b" || flag == "--bitdepth") && i + 1 < args.length() {
      match parse_uint_str(args[i + 1]) {
        Some(v) if v == 16 || v == 24 || v == 32 => bit_depth = v
        _ => {
          println("Error: bit depth must be 16, 24, or 32")
          return 1
        }
      }
      i += 2
    } else if (flag == "-r" || flag == "--srate") && i + 1 < args.length() {
      match parse_uint_str(args[i + 1]) {
        Some(hz) if hz > 0 => out_hz_opt = Some(hz)
        _ => {
          println("Error: invalid output sample rate '\{args[i + 1]}'")
          return 1
        }
      }
      i += 2
    } else if flag == "--drop" && i + 1 < args.length() {
      match parse_drop_spec(args[i + 1]) {
        Some((s, c)) => {
          drop_start = s
          drop_count = c
        }
        None => {
          println("Error: --drop expects <start:count>, e.g. 10:3")
          return 1
        }
      }
      i += 2
    } else {
      println("Error: unrecognized or incomplete option '\{flag}'")
      return 1
    }
  }
  try {
    let lc3_bytes = @fs.read_file_to_bytes(in_path)
    let t0 = @env.now()
    let lc3_file = @lc3.Lc3File::parse(lc3_bytes)
    let hdr = lc3_file.header
    let out_hz = match out_hz_opt {
      Some(hz) => hz
      None => hdr.sample_rate.to_hz()
    }
    let (wav_bytes, plc_cnt) = if drop_count <= 0 {
      lc3_file.decode_to_wav_rate_with_plc(out_hz, bit_depth~)
    } else {
      let sdec = @lc3.StreamDecoder::new(
        hdr.frame_duration,
        hdr.sample_rate,
        hdr.channels,
        total_samples=hdr.total_samples,
      )
      let chunks : Array[Double] = []
      for f = 0; f < lc3_file.frames.length(); f = f + 1 {
        let dropped = f >= drop_start && f - drop_start < drop_count
        let blk = if dropped {
          sdec.push_plc_f64()
        } else {
          sdec.push_frame_f64(lc3_file.frames[f])
        }
        for v in blk {
          chunks.push(v)
        }
      }
      let base_f = FixedArray::from_array(chunks)
      let final_f = @lc3.resample_pcm_f64(
        base_f,
        hdr.channels,
        hdr.sample_rate.to_hz(),
        out_hz,
      )
      let wav = if bit_depth == 16 {
        let s16 = FixedArray::makei(final_f.length(), fn(k) {
          let v = final_f[k] * 32768.0
          @lc3.sat16(
            if v >= 0.0 {
              (v + 0.5).to_int()
            } else {
              (v - 0.5).to_int()
            },
          )
        })
        @lc3.encode_wav_s16(s16, out_hz, hdr.channels)
      } else if bit_depth == 24 {
        let s24 = FixedArray::makei(final_f.length(), fn(k) {
          let v = final_f[k] * 8388608.0
          @lc3.sat24(
            if v >= 0.0 {
              (v + 0.5).to_int()
            } else {
              (v - 0.5).to_int()
            },
          )
        })
        @lc3.encode_wav_s24(s24, out_hz, hdr.channels)
      } else {
        @lc3.encode_wav_f32(final_f, out_hz, hdr.channels)
      }
      (wav, sdec.concealed_channels())
    }
    let elapsed_ms = (@env.now() - t0).to_int()
    @fs.write_bytes_to_file(out_path, wav_bytes)
    println(
      "Decoded \{in_path} (\{hdr.sample_rate.to_hz()} Hz, \{hdr.frame_duration.to_us()} us, \{hdr.bitrate} bps, \{hdr.channels} ch) -> \{out_path}",
    )
    println(
      "  WAV output : \{out_hz} Hz | \{bit_depth}-bit | \{wav_bytes.length()} B | PLC concealed=\{plc_cnt} | \{elapsed_ms} ms",
    )
    0
  } catch {
    e => {
      println("Decode failed: \{@debug.to_string(e)}")
      1
    }
  }
}

///|
fn cmd_info(args : Array[String]) -> Int32 {
  if args.length() < 3 {
    println("Error: info requires <input.lc3>")
    return 1
  }
  let in_path = args[2]
  try {
    let raw = @fs.read_file_to_bytes(in_path)
    let lc3 = @lc3.Lc3File::parse(raw)
    let hdr = lc3.header
    let dur_ms = hdr.total_samples.to_double() *
      1000.0 /
      hdr.sample_rate.to_hz().to_double()
    let bw_counts : FixedArray[Int32] = FixedArray::make(5, 0)
    let mut gain_min = 255
    let mut gain_max = 0
    let mut lsb_cnt = 0
    let mut pitch_cnt = 0
    let mut ltpf_cnt = 0
    let mut pitch_sum = 0.0
    let mut ch_frames = 0
    for f = 0; f < lc3.frames.length(); f = f + 1 {
      let blk = lc3.frames[f]
      let mut off = 0
      for ich = 0; ich < hdr.channels; ich = ich + 1 {
        let fbytes = blk.length() / hdr.channels +
          (if ich < blk.length() % hdr.channels { 1 } else { 0 })
        let info = @lc3.probe_frame(
          blk,
          hdr.frame_duration,
          hdr.sample_rate,
          offset=off,
          len=fbytes,
        )
        bw_counts[info.bandwidth.index()] += 1
        if info.global_gain_index < gain_min {
          gain_min = info.global_gain_index
        }
        if info.global_gain_index > gain_max {
          gain_max = info.global_gain_index
        }
        if info.lsb_mode {
          lsb_cnt += 1
        }
        if info.pitch_present {
          pitch_cnt += 1
          pitch_sum += info.pitch_hz
        }
        if info.ltpf_active {
          ltpf_cnt += 1
        }
        ch_frames += 1
        off += fbytes
      }
    }
    let avg_pitch = if pitch_cnt > 0 {
      fmt_2dp(pitch_sum / pitch_cnt.to_double()) + " Hz"
    } else {
      "n/a"
    }
    println("LC3 Bitstream Inspection: \{in_path} (\{raw.length()} B)")
    println(
      "  Header     : magic=0xCC1C | \{hdr.sample_rate.to_hz()} Hz | \{hdr.frame_duration.to_us()} us | \{hdr.bitrate} bps | \{hdr.channels} ch",
    )
    println(
      "  Duration   : \{hdr.total_samples} samples/ch (\{fmt_2dp(dur_ms)} ms) across \{lc3.frames.length()} frame blocks (\{ch_frames} channel-frames)",
    )
    println(
      "  Bandwidth  : NB(4k)=\{bw_counts[0]} WB(8k)=\{bw_counts[1]} SSWB(12k)=\{bw_counts[2]} SWB(16k)=\{bw_counts[3]} FB(20k)=\{bw_counts[4]}",
    )
    println(
      "  Quantizer  : global_gain_idx=[\{gain_min}..\{gain_max}] | lsb_mode_frames=\{lsb_cnt}",
    )
    println(
      "  Voiced LTPF: pitch_present=\{pitch_cnt}/\{ch_frames} | ltpf_active=\{ltpf_cnt}/\{ch_frames} | mean_f0=\{avg_pitch}",
    )
    0
  } catch {
    e => {
      println("Info failed: \{@debug.to_string(e)}")
      1
    }
  }
}

///|
fn cmd_verify(args : Array[String]) -> Int32 {
  if args.length() < 3 {
    println("Error: verify requires <input.wav>")
    return 1
  }
  let in_path = args[2]
  let mut bitrate_opt : Int32? = None
  let mut dt = @lc3.FrameDuration::Dt10m
  let mut sr_opt : @lc3.SampleRate? = None
  let mut i = 3
  while i < args.length() {
    let flag = args[i]
    if (flag == "-b" || flag == "--bitrate") && i + 1 < args.length() {
      match parse_uint_str(args[i + 1]) {
        Some(v) if v > 0 => bitrate_opt = Some(v)
        _ => {
          println("Error: invalid bitrate '\{args[i + 1]}'")
          return 1
        }
      }
      i += 2
    } else if (flag == "-m" || flag == "--frame-ms") && i + 1 < args.length() {
      match parse_dt_arg(args[i + 1]) {
        Some(d) => dt = d
        None => {
          println("Error: invalid frame duration '\{args[i + 1]}'")
          return 1
        }
      }
      i += 2
    } else if (flag == "-r" || flag == "--srate") && i + 1 < args.length() {
      let parsed_sr = match parse_uint_str(args[i + 1]) {
        Some(hz) => Ok(@lc3.SampleRate::from_hz(hz)) catch { _ => Err(()) }
        None => Err(())
      }
      match parsed_sr {
        Ok(s) => sr_opt = Some(s)
        Err(_) => {
          println("Error: -r rate must be 8000, 16000, 24000, 32000, or 48000")
          return 1
        }
      }
      i += 2
    } else {
      println("Error: unrecognized option '\{flag}'")
      return 1
    }
  }
  try {
    let wav_bytes = @fs.read_file_to_bytes(in_path)
    let (orig_f, in_hz, ch) = read_wav_as_f64(wav_bytes)
    let target_sr = match sr_opt {
      Some(s) => s
      None => @lc3.nearest_lc3_sample_rate(in_hz)
    }
    let bitrate = match bitrate_opt {
      Some(b) => b
      None => if target_sr.to_hz() <= 16000 { 32000 * ch } else { 64000 * ch }
    }
    let lc3 = @lc3.Lc3File::from_wav_auto(wav_bytes, dt, bitrate, sr=target_sr)
    let lc3_bin = lc3.to_bytes()
    let out_wav_f = lc3.decode_to_wav_rate(in_hz, bit_depth=32)
    let dec_f = @lc3.parse_wav_f64(out_wav_f).samples
    let n = if orig_f.length() < dec_f.length() {
      orig_f.length()
    } else {
      dec_f.length()
    }
    let mut sig_e = 0.0
    let mut err_e = 0.0
    let mut max_d = 0.0
    for k = 0; k < n; k = k + 1 {
      let r = orig_f[k]
      let d = r - dec_f[k]
      sig_e += r * r
      err_e += d * d
      if d.abs() > max_d {
        max_d = d.abs()
      }
    }
    let snr = if err_e > 0.0 {
      4.34294481903251827651 * @math.ln(sig_e / err_e)
    } else {
      999.0
    }
    let rms_s16 = if n > 0 {
      (err_e / n.to_double()).sqrt() * 32768.0
    } else {
      0.0
    }
    let max_s16 = (max_d * 32768.0 + 0.5).to_int()
    let ratio = wav_bytes.length().to_double() / lc3_bin.length().to_double()
    println("LC3 Roundtrip Verification: \{in_path}")
    println(
      "  Config : \{in_hz} Hz (\{ch} ch) -> LC3 \{target_sr.to_hz()} Hz / \{dt.to_us()} us / \{lc3.header.bitrate} bps (\{lc3.frames.length()} frames)",
    )
    println(
      "  Size   : \{wav_bytes.length()} B -> \{lc3_bin.length()} B (\{fmt_2dp(ratio)}x)",
    )
    println(
      "  Quality: SNR=\{fmt_2dp(snr)} dB | RMS_err=\{fmt_2dp(rms_s16)} LSB16 | Max_err=\{max_s16} LSB16",
    )
    0
  } catch {
    e => {
      println("Verify failed: \{@debug.to_string(e)}")
      1
    }
  }
}

///|
fn run_self_demo() -> Int32 {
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
    let f0_info = @lc3.probe_frame(
      ref_lc3.frames[1],
      hdr.frame_duration,
      hdr.sample_rate,
    )
    println("================================================================")
    println("  moon_bluetooth_lc3_codec 0.3.4 — Production Codec Self-Check")
    println("================================================================")
    println(
      "[1] google/liblc3 decode & probe : \{hdr.sample_rate.to_hz()} Hz | \{hdr.frame_duration.to_us()} us | \{hdr.bitrate} bps | \{ref_lc3.frames.length()} frames",
    )
    println(
      "    -> \{ref_pcm.length()} samples @ \{ref_hz} Hz | PLC=\{ref_plc} | RMS=\{compute_rms(ref_pcm)} | WAV=\{ref_wav.length()} B | F1 gain=\{f0_info.global_gain_index} f0=\{fmt_2dp(f0_info.pitch_hz)} Hz",
    )
    let pi = 3.14159265358979323846
    let n_samples = 1600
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
    let snr = compute_snr_db(orig_pcm, rt_pcm)
    let raw_bytes = n_samples * 2
    let ratio = raw_bytes.to_double() / lc3_bin.length().to_double()
    println(
      "[2] pure-MoonBit WAV<->.lc3      : \{n_samples} samples @ \{rt_hz} Hz | 32000 bps | \{raw_bytes} B -> \{lc3_bin.length()} B (\{fmt_2dp(ratio)}x) | SNR=\{fmt_2dp(snr)} dB | PLC=\{rt_plc}",
    )
    let senc = @lc3.StreamEncoder::new(Dt10m, Sr16k, 1, 32000)
    let sdec = @lc3.StreamDecoder::new(Dt10m, Sr16k, 1, total_samples=n_samples)
    let sframes : Array[Bytes] = []
    let mut pos = 0
    while pos < n_samples {
      let clen = if n_samples - pos < 128 { n_samples - pos } else { 128 }
      let chunk = FixedArray::makei(clen, fn(k) { orig_pcm[pos + k] })
      for b in senc.push_s16(chunk) {
        sframes.push(b)
      }
      pos += clen
    }
    for b in senc.flush() {
      sframes.push(b)
    }
    for f = 0; f < sframes.length(); f = f + 1 {
      let _ = if f == 3 || f == 4 {
        sdec.push_plc_s16()
      } else {
        sdec.push_frame_s16(sframes[f])
      }
    }
    println(
      "[3] 128-sample StreamCodec + PLC : \{sframes.length()} frames emitted | decoded=\{sdec.decoded_samples()} samples | concealed=\{sdec.concealed_channels()}",
    )
    let s24_44k : FixedArray[Int32] = FixedArray::makei(2205, fn(i) {
      let t = i.to_double() / 44100.0
      @lc3.sat24((3200000.0 * @math.sin(2.0 * pi * 520.0 * t)).to_int())
    })
    let wav44_in = @lc3.encode_wav_s24(s24_44k, 44100, 1)
    let lc3_44 = @lc3.Lc3File::from_wav_auto(wav44_in, Dt10m, 96000)
    let wav44_out = lc3_44.decode_to_wav_rate(44100, bit_depth=24)
    println(
      "[4] 44.1 kHz 24-bit WAV auto-sinc: in=\{wav44_in.length()} B -> LC3 48k (\{lc3_44.to_bytes().length()} B) -> out 44.1k 24-bit (\{wav44_out.length()} B)",
    )
    println(
      "  Tip: run with `encode <in.wav> <out.lc3>`, `decode <in.lc3> <out.wav>`, `info <in.lc3>`, or `--help`.",
    )
    println("================================================================")
    0
  } catch {
    e => {
      println("Error: \{@debug.to_string(e)}")
      1
    }
  }
}

///|
fn main {
  let args = @env.args()
  if args.length() <= 1 || args[1] == "demo" {
    let code = run_self_demo()
    if code != 0 {
      @env.exit(code)
    }
    return
  }
  let sub = args[1]
  let code = match sub {
    "version" | "-V" | "--version" => {
      println("moon_bluetooth_lc3_codec 0.3.4")
      0
    }
    "help" | "-h" | "--help" => {
      print_usage()
      0
    }
    "encode" => cmd_encode(args)
    "decode" => cmd_decode(args)
    "info" => cmd_info(args)
    "verify" => cmd_verify(args)
    _ => {
      println("Unknown command '\{sub}'.")
      print_usage()
      1
    }
  }
  if code != 0 {
    @env.exit(code)
  }
}
