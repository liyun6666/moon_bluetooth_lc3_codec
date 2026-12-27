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
/// Scalar-exported Wasm-GC / JS bridge for the browser LC3 audio playground
/// and reproducible encode/decode RTF benchmarking.

///|
priv struct DemoState {
  mut sr_hz : Int32
  mut dt_us : Int32
  mut bitrate : Int32
  mut channels : Int32
  in_pcm : Array[Int32]
  in_lc3 : Array[Byte]
  in_wav : Array[Byte]
  mut cached_lc3 : @lc3.Lc3File?
  mut last_drop_start : Int32
  mut last_drop_count : Int32
  mut out_lc3 : Bytes
  mut out_pcm : FixedArray[Int32]
  mut out_wav : Bytes
  mut out_sr : Int32
  mut out_ch : Int32
  mut out_bitrate : Int32
  mut out_dt_us : Int32
  mut out_frames : Int32
  mut out_plc : Int32
  mut probe_bw : Int32
  mut probe_nyquist : Int32
  mut probe_gain : Int32
  mut probe_lsb : Int32
  mut probe_nq : Int32
  mut probe_tns_ord0 : Int32
  mut probe_pitch_present : Int32
  mut probe_ltpf_active : Int32
  mut probe_pitch_hz_x100 : Int32
  mut probe_sns_lf : Int32
  mut probe_sns_hf : Int32
}

///|
let state : DemoState = {
  sr_hz: 16000,
  dt_us: 10000,
  bitrate: 32000,
  channels: 1,
  in_pcm: [],
  in_lc3: [],
  in_wav: [],
  cached_lc3: None,
  last_drop_start: 0,
  last_drop_count: 0,
  out_lc3: Bytes::make(0, b'\x00'),
  out_pcm: FixedArray::make(0, 0),
  out_wav: Bytes::make(0, b'\x00'),
  out_sr: 0,
  out_ch: 0,
  out_bitrate: 0,
  out_dt_us: 0,
  out_frames: 0,
  out_plc: 0,
  probe_bw: 0,
  probe_nyquist: 0,
  probe_gain: 0,
  probe_lsb: 0,
  probe_nq: 0,
  probe_tns_ord0: 0,
  probe_pitch_present: 0,
  probe_ltpf_active: 0,
  probe_pitch_hz_x100: 0,
  probe_sns_lf: 0,
  probe_sns_hf: 0,
}

///|
#export_name("lc3_demo_reset_pcm")
pub fn lc3_demo_reset_pcm(
  sr_hz : Int32,
  dt_us : Int32,
  bitrate : Int32,
  channels : Int32,
) -> Int32 {
  state.sr_hz = sr_hz
  state.dt_us = dt_us
  state.bitrate = bitrate
  state.channels = channels
  state.in_pcm.clear()
  try {
    let dt = @lc3.FrameDuration::from_us(dt_us)
    let sr = @lc3.SampleRate::from_hz(sr_hz)
    @lc3.frame_samples(dt, sr)
  } catch {
    _ => -1
  }
}

///|
fn get_parsed_lc3() -> @lc3.Lc3File raise @lc3.Lc3Error {
  match state.cached_lc3 {
    Some(f) => f
    None => {
      let raw = Bytes::makei(state.in_lc3.length(), fn(i) { state.in_lc3[i] })
      let f = @lc3.Lc3File::parse(raw)
      state.cached_lc3 = Some(f)
      f
    }
  }
}

///|
#export_name("lc3_demo_push_pcm")
pub fn lc3_demo_push_pcm(sample : Int32) -> Unit {
  state.in_pcm.push(@lc3.sat16(sample))
}

///|
#export_name("lc3_demo_push_pcm_s16x2")
pub fn lc3_demo_push_pcm_s16x2(packed : Int32, count : Int32) -> Unit {
  if count >= 1 {
    let lo = packed & 0xFFFF
    state.in_pcm.push(if lo >= 32768 { lo - 65536 } else { lo })
  }
  if count >= 2 {
    let hi = (packed >> 16) & 0xFFFF
    state.in_pcm.push(if hi >= 32768 { hi - 65536 } else { hi })
  }
}

///|
#export_name("lc3_demo_get_pcm_s16x2")
pub fn lc3_demo_get_pcm_s16x2(i : Int32) -> Int32 {
  let len = state.out_pcm.length()
  let s0 = if i >= 0 && i < len { state.out_pcm[i] & 0xFFFF } else { 0 }
  let s1 = if i + 1 >= 0 && i + 1 < len {
    state.out_pcm[i + 1] & 0xFFFF
  } else {
    0
  }
  s0 | (s1 << 16)
}

///|
#export_name("lc3_demo_encode")
pub fn lc3_demo_encode() -> Int32 {
  try {
    let dt = @lc3.FrameDuration::from_us(state.dt_us)
    let sr = @lc3.SampleRate::from_hz(state.sr_hz)
    let pcm = FixedArray::from_array(state.in_pcm)
    let file = @lc3.Lc3File::from_pcm_s16(
      dt,
      sr,
      state.bitrate,
      state.channels,
      pcm,
    )
    let raw = file.to_bytes()
    state.out_lc3 = raw
    state.in_lc3.clear()
    for i = 0; i < raw.length(); i = i + 1 {
      state.in_lc3.push(raw[i])
    }
    state.cached_lc3 = Some(file)
    state.out_sr = file.header.sample_rate.to_hz()
    state.out_ch = file.header.channels
    state.out_bitrate = file.header.bitrate
    state.out_dt_us = file.header.frame_duration.to_us()
    state.out_frames = file.frames.length()
    raw.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_get_lc3_byte")
pub fn lc3_demo_get_lc3_byte(i : Int32) -> Int32 {
  if i < 0 || i >= state.out_lc3.length() {
    -1
  } else {
    state.out_lc3[i].to_int()
  }
}

///|
#export_name("lc3_demo_reset_lc3")
pub fn lc3_demo_reset_lc3() -> Unit {
  state.in_lc3.clear()
  state.cached_lc3 = None
}

///|
#export_name("lc3_demo_push_lc3_byte")
pub fn lc3_demo_push_lc3_byte(b : Int32) -> Unit {
  state.in_lc3.push((b & 0xFF).to_byte())
  state.cached_lc3 = None
}

///|
#export_name("lc3_demo_decode_with_plc")
pub fn lc3_demo_decode_with_plc(
  drop_start : Int32,
  drop_count : Int32,
) -> Int32 {
  try {
    let lc3 = get_parsed_lc3()
    let hdr = lc3.header
    state.out_sr = hdr.sample_rate.to_hz()
    state.out_ch = hdr.channels
    state.out_bitrate = hdr.bitrate
    state.out_dt_us = hdr.frame_duration.to_us()
    state.out_frames = lc3.frames.length()
    let ch = hdr.channels
    let mdec = @lc3.MultiChannelDecoder::new(
      hdr.frame_duration,
      hdr.sample_rate,
      ch,
    )
    let frame_s = mdec.frame_samples()
    let delay_s = mdec.delay_samples()
    let pcm_samples = hdr.total_samples
    if pcm_samples < 0 ||
      pcm_samples > 2147483647 - delay_s ||
      pcm_samples.to_int64() * ch.to_int64() > 2147483647L {
      return -1
    }
    let encode_samples = pcm_samples + delay_s
    let out : FixedArray[Int32] = FixedArray::make(pcm_samples * ch, 0)
    let frame_pcm : FixedArray[Int32] = FixedArray::make(frame_s * ch, 0)
    let mut written = 0
    let mut plc_cnt = 0
    let mut f = 0
    while f * frame_s < encode_samples {
      let dropped = drop_count > 0 &&
        drop_start >= 0 &&
        f >= drop_start &&
        f - drop_start < drop_count
      if f < lc3.frames.length() && lc3.frames[f].length() > 0 && !dropped {
        plc_cnt += mdec.decode_block_s16(lc3.frames[f], frame_pcm)
      } else {
        plc_cnt += mdec.decode_plc_block_s16(frame_pcm)
      }
      let pcm_off = if f > 0 { 0 } else { encode_samples - pcm_samples }
      let avail = frame_s - pcm_off
      let remain = encode_samples - f * frame_s - pcm_off
      let nwrite = if avail < remain { avail } else { remain }
      for s = 0; s < nwrite; s = s + 1 {
        let sb = (pcm_off + s) * ch
        let db = (written + s) * ch
        for c = 0; c < ch; c = c + 1 {
          out[db + c] = frame_pcm[sb + c]
        }
      }
      written += nwrite
      f += 1
    }
    state.last_drop_start = drop_start
    state.last_drop_count = drop_count
    state.out_pcm = out
    state.out_plc = plc_cnt
    out.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_get_pcm")
pub fn lc3_demo_get_pcm(i : Int32) -> Int32 {
  if i < 0 || i >= state.out_pcm.length() {
    0
  } else {
    state.out_pcm[i]
  }
}

///|
#export_name("lc3_demo_get_plc_count")
pub fn lc3_demo_get_plc_count() -> Int32 {
  state.out_plc
}

///|
#export_name("lc3_demo_get_frame_count")
pub fn lc3_demo_get_frame_count() -> Int32 {
  state.out_frames
}

///|
#export_name("lc3_demo_get_header_sr")
pub fn lc3_demo_get_header_sr() -> Int32 {
  state.out_sr
}

///|
#export_name("lc3_demo_get_header_ch")
pub fn lc3_demo_get_header_ch() -> Int32 {
  state.out_ch
}

///|
#export_name("lc3_demo_get_header_bitrate")
pub fn lc3_demo_get_header_bitrate() -> Int32 {
  state.out_bitrate
}

///|
#export_name("lc3_demo_get_header_dt_us")
pub fn lc3_demo_get_header_dt_us() -> Int32 {
  state.out_dt_us
}

///|
#export_name("lc3_demo_build_wav")
pub fn lc3_demo_build_wav() -> Int32 {
  if state.out_sr <= 0 || state.out_ch <= 0 {
    return -1
  }
  let wav = @lc3.encode_wav_s16(state.out_pcm, state.out_sr, state.out_ch)
  state.out_wav = wav
  wav.length()
}

///|
#export_name("lc3_demo_build_wav_s24")
pub fn lc3_demo_build_wav_s24() -> Int32 {
  try {
    let lc3 = get_parsed_lc3()
    let hdr = lc3.header
    let ch = hdr.channels
    let mdec = @lc3.MultiChannelDecoder::new(
      hdr.frame_duration,
      hdr.sample_rate,
      ch,
    )
    let frame_s = mdec.frame_samples()
    let delay_s = mdec.delay_samples()
    let pcm_samples = hdr.total_samples
    if pcm_samples < 0 ||
      pcm_samples > 2147483647 - delay_s ||
      pcm_samples.to_int64() * ch.to_int64() > 2147483647L {
      return -1
    }
    let encode_samples = pcm_samples + delay_s
    let out : FixedArray[Int32] = FixedArray::make(pcm_samples * ch, 0)
    let frame_pcm : FixedArray[Int32] = FixedArray::make(frame_s * ch, 0)
    let drop_start = state.last_drop_start
    let drop_count = state.last_drop_count
    let mut written = 0
    let mut f = 0
    while f * frame_s < encode_samples {
      let dropped = drop_count > 0 &&
        drop_start >= 0 &&
        f >= drop_start &&
        f - drop_start < drop_count
      let _ = if f < lc3.frames.length() &&
        lc3.frames[f].length() > 0 &&
        !dropped {
        mdec.decode_block_s24(lc3.frames[f], frame_pcm)
      } else {
        mdec.decode_plc_block_s24(frame_pcm)
      }
      let pcm_off = if f > 0 { 0 } else { encode_samples - pcm_samples }
      let avail = frame_s - pcm_off
      let remain = encode_samples - f * frame_s - pcm_off
      let nwrite = if avail < remain { avail } else { remain }
      for s = 0; s < nwrite; s = s + 1 {
        let sb = (pcm_off + s) * ch
        let db = (written + s) * ch
        for c = 0; c < ch; c = c + 1 {
          out[db + c] = frame_pcm[sb + c]
        }
      }
      written += nwrite
      f += 1
    }
    let wav = @lc3.encode_wav_s24(out, hdr.sample_rate.to_hz(), ch)
    state.out_wav = wav
    wav.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_build_wav_f32")
pub fn lc3_demo_build_wav_f32() -> Int32 {
  try {
    let lc3 = get_parsed_lc3()
    let hdr = lc3.header
    let ch = hdr.channels
    let mdec = @lc3.MultiChannelDecoder::new(
      hdr.frame_duration,
      hdr.sample_rate,
      ch,
    )
    let frame_s = mdec.frame_samples()
    let delay_s = mdec.delay_samples()
    let pcm_samples = hdr.total_samples
    if pcm_samples < 0 ||
      pcm_samples > 2147483647 - delay_s ||
      pcm_samples.to_int64() * ch.to_int64() > 2147483647L {
      return -1
    }
    let encode_samples = pcm_samples + delay_s
    let out : FixedArray[Double] = FixedArray::make(pcm_samples * ch, 0.0)
    let frame_pcm : FixedArray[Double] = FixedArray::make(frame_s * ch, 0.0)
    let drop_start = state.last_drop_start
    let drop_count = state.last_drop_count
    let mut written = 0
    let mut f = 0
    while f * frame_s < encode_samples {
      let dropped = drop_count > 0 &&
        drop_start >= 0 &&
        f >= drop_start &&
        f - drop_start < drop_count
      let _ = if f < lc3.frames.length() &&
        lc3.frames[f].length() > 0 &&
        !dropped {
        mdec.decode_block_f64(lc3.frames[f], frame_pcm)
      } else {
        mdec.decode_plc_block_f64(frame_pcm)
      }
      let pcm_off = if f > 0 { 0 } else { encode_samples - pcm_samples }
      let avail = frame_s - pcm_off
      let remain = encode_samples - f * frame_s - pcm_off
      let nwrite = if avail < remain { avail } else { remain }
      for s = 0; s < nwrite; s = s + 1 {
        let sb = (pcm_off + s) * ch
        let db = (written + s) * ch
        for c = 0; c < ch; c = c + 1 {
          out[db + c] = frame_pcm[sb + c]
        }
      }
      written += nwrite
      f += 1
    }
    let wav = @lc3.encode_wav_f32(out, hdr.sample_rate.to_hz(), ch)
    state.out_wav = wav
    wav.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_get_wav_byte")
pub fn lc3_demo_get_wav_byte(i : Int32) -> Int32 {
  if i < 0 || i >= state.out_wav.length() {
    -1
  } else {
    state.out_wav[i].to_int()
  }
}

///|
#export_name("lc3_demo_reset_wav_in")
pub fn lc3_demo_reset_wav_in() -> Unit {
  state.in_wav.clear()
}

///|
#export_name("lc3_demo_push_wav_u32")
pub fn lc3_demo_push_wav_u32(word : Int32, valid_bytes : Int32) -> Unit {
  let n = if valid_bytes < 0 {
    0
  } else if valid_bytes > 4 {
    4
  } else {
    valid_bytes
  }
  for k = 0; k < n; k = k + 1 {
    state.in_wav.push(((word >> (k * 8)) & 0xFF).to_byte())
  }
}

///|
#export_name("lc3_demo_push_lc3_u32")
pub fn lc3_demo_push_lc3_u32(word : Int32, valid_bytes : Int32) -> Unit {
  let n = if valid_bytes < 0 {
    0
  } else if valid_bytes > 4 {
    4
  } else {
    valid_bytes
  }
  for k = 0; k < n; k = k + 1 {
    state.in_lc3.push(((word >> (k * 8)) & 0xFF).to_byte())
  }
  state.cached_lc3 = None
}

///|
#export_name("lc3_demo_get_lc3_u32")
pub fn lc3_demo_get_lc3_u32(off : Int32) -> Int32 {
  let len = state.out_lc3.length()
  let mut w = 0
  for k = 0; k < 4; k = k + 1 {
    if off + k >= 0 && off + k < len {
      w = w | (state.out_lc3[off + k].to_int() << (k * 8))
    }
  }
  w
}

///|
#export_name("lc3_demo_get_wav_u32")
pub fn lc3_demo_get_wav_u32(off : Int32) -> Int32 {
  let len = state.out_wav.length()
  let mut w = 0
  for k = 0; k < 4; k = k + 1 {
    if off + k >= 0 && off + k < len {
      w = w | (state.out_wav[off + k].to_int() << (k * 8))
    }
  }
  w
}

///|
#export_name("lc3_demo_encode_wav_auto")
pub fn lc3_demo_encode_wav_auto(
  dt_us : Int32,
  bitrate : Int32,
  sr_hz_or_zero : Int32,
) -> Int32 {
  try {
    let dt = @lc3.FrameDuration::from_us(dt_us)
    let wav_raw = Bytes::makei(state.in_wav.length(), fn(i) { state.in_wav[i] })
    let file = if sr_hz_or_zero > 0 {
      let target_sr = @lc3.SampleRate::from_hz(sr_hz_or_zero)
      @lc3.Lc3File::from_wav_auto(wav_raw, dt, bitrate, sr=target_sr)
    } else {
      @lc3.Lc3File::from_wav_auto(wav_raw, dt, bitrate)
    }
    let raw = file.to_bytes()
    state.out_lc3 = raw
    state.in_lc3.clear()
    for i = 0; i < raw.length(); i = i + 1 {
      state.in_lc3.push(raw[i])
    }
    state.cached_lc3 = Some(file)
    state.out_sr = file.header.sample_rate.to_hz()
    state.out_ch = file.header.channels
    state.out_bitrate = file.header.bitrate
    state.out_dt_us = file.header.frame_duration.to_us()
    state.out_frames = file.frames.length()
    raw.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_build_wav_rate")
pub fn lc3_demo_build_wav_rate(out_hz : Int32, bit_depth : Int32) -> Int32 {
  try {
    let lc3 = get_parsed_lc3()
    let hdr = lc3.header
    let target_hz = if out_hz > 0 { out_hz } else { hdr.sample_rate.to_hz() }
    if state.last_drop_count <= 0 {
      let wav = lc3.decode_to_wav_rate(target_hz, bit_depth~)
      state.out_wav = wav
      return wav.length()
    }
    let sdec = @lc3.StreamDecoder::new(
      hdr.frame_duration,
      hdr.sample_rate,
      hdr.channels,
      total_samples=hdr.total_samples,
    )
    let chunks : Array[Double] = []
    let ds = state.last_drop_start
    let dc = state.last_drop_count
    for f = 0; f < lc3.frames.length(); f = f + 1 {
      let dropped = dc > 0 && ds >= 0 && f >= ds && f - ds < dc
      let blk = if dropped {
        sdec.push_plc_f64()
      } else {
        sdec.push_frame_f64(lc3.frames[f])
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
      target_hz,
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
      @lc3.encode_wav_s16(s16, target_hz, hdr.channels)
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
      @lc3.encode_wav_s24(s24, target_hz, hdr.channels)
    } else {
      @lc3.encode_wav_f32(final_f, target_hz, hdr.channels)
    }
    state.out_wav = wav
    wav.length()
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_probe_frame")
pub fn lc3_demo_probe_frame(frame_idx : Int32, ch_idx : Int32) -> Int32 {
  try {
    let lc3 = get_parsed_lc3()
    let hdr = lc3.header
    if frame_idx < 0 ||
      frame_idx >= lc3.frames.length() ||
      ch_idx < 0 ||
      ch_idx >= hdr.channels {
      return -1
    }
    let blk = lc3.frames[frame_idx]
    let mut off = 0
    for c = 0; c < ch_idx; c = c + 1 {
      off += blk.length() / hdr.channels +
        (if c < blk.length() % hdr.channels { 1 } else { 0 })
    }
    let fbytes = blk.length() / hdr.channels +
      (if ch_idx < blk.length() % hdr.channels { 1 } else { 0 })
    let info = @lc3.probe_frame(
      blk,
      hdr.frame_duration,
      hdr.sample_rate,
      offset=off,
      len=fbytes,
    )
    state.probe_bw = info.bandwidth.index()
    state.probe_nyquist = info.nyquist_hz
    state.probe_gain = info.global_gain_index
    state.probe_lsb = if info.lsb_mode { 1 } else { 0 }
    state.probe_nq = info.last_nonzero_tuple
    state.probe_tns_ord0 = if info.tns_orders.length() > 0 {
      info.tns_orders[0]
    } else {
      0
    }
    state.probe_pitch_present = if info.pitch_present { 1 } else { 0 }
    state.probe_ltpf_active = if info.ltpf_active { 1 } else { 0 }
    state.probe_pitch_hz_x100 = (info.pitch_hz * 100.0 + 0.5).to_int()
    state.probe_sns_lf = info.sns_lf_cb
    state.probe_sns_hf = info.sns_hf_cb
    info.frame_bytes
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_probe_get_bw")
pub fn lc3_demo_probe_get_bw() -> Int32 {
  state.probe_bw
}

///|
#export_name("lc3_demo_probe_get_nyquist")
pub fn lc3_demo_probe_get_nyquist() -> Int32 {
  state.probe_nyquist
}

///|
#export_name("lc3_demo_probe_get_gain")
pub fn lc3_demo_probe_get_gain() -> Int32 {
  state.probe_gain
}

///|
#export_name("lc3_demo_probe_get_lsb")
pub fn lc3_demo_probe_get_lsb() -> Int32 {
  state.probe_lsb
}

///|
#export_name("lc3_demo_probe_get_nq")
pub fn lc3_demo_probe_get_nq() -> Int32 {
  state.probe_nq
}

///|
#export_name("lc3_demo_probe_get_tns_ord0")
pub fn lc3_demo_probe_get_tns_ord0() -> Int32 {
  state.probe_tns_ord0
}

///|
#export_name("lc3_demo_probe_get_pitch_present")
pub fn lc3_demo_probe_get_pitch_present() -> Int32 {
  state.probe_pitch_present
}

///|
#export_name("lc3_demo_probe_get_ltpf_active")
pub fn lc3_demo_probe_get_ltpf_active() -> Int32 {
  state.probe_ltpf_active
}

///|
#export_name("lc3_demo_probe_get_pitch_hz_x100")
pub fn lc3_demo_probe_get_pitch_hz_x100() -> Int32 {
  state.probe_pitch_hz_x100
}

///|
#export_name("lc3_demo_probe_get_sns_lf")
pub fn lc3_demo_probe_get_sns_lf() -> Int32 {
  state.probe_sns_lf
}

///|
#export_name("lc3_demo_probe_get_sns_hf")
pub fn lc3_demo_probe_get_sns_hf() -> Int32 {
  state.probe_sns_hf
}

///|
fn bench_pcm(n_samples : Int32, sr_hz : Int32) -> FixedArray[Int32] {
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
let last_bench_frame : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///|
#export_name("lc3_demo_bench_enc")
pub fn lc3_demo_bench_enc(
  sr_hz : Int32,
  dt_us : Int32,
  bitrate : Int32,
  ch : Int32,
  nframes : Int32,
) -> Int32 {
  try {
    let dt = @lc3.FrameDuration::from_us(dt_us)
    let sr = @lc3.SampleRate::from_hz(sr_hz)
    let ns = @lc3.frame_samples(dt, sr)
    let block_bytes = @lc3.frame_block_bytes(dt, ch, bitrate)
    let pcm = bench_pcm(ns * ch, sr_hz)
    let enc = @lc3.MultiChannelEncoder::new(dt, sr, ch)
    let mut sum = 0
    for _f = 0; _f < nframes; _f = _f + 1 {
      let b = enc.encode_block_s16(pcm, block_bytes)
      last_bench_frame.val = b
      sum += b[0].to_int()
    }
    sum
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_bench_dec")
pub fn lc3_demo_bench_dec(
  sr_hz : Int32,
  dt_us : Int32,
  bitrate : Int32,
  ch : Int32,
  nframes : Int32,
) -> Int32 {
  try {
    let dt = @lc3.FrameDuration::from_us(dt_us)
    let sr = @lc3.SampleRate::from_hz(sr_hz)
    let ns = @lc3.frame_samples(dt, sr)
    let block_bytes = @lc3.frame_block_bytes(dt, ch, bitrate)
    let pcm = bench_pcm(ns * ch, sr_hz)
    let enc = @lc3.MultiChannelEncoder::new(dt, sr, ch)
    let frame = if last_bench_frame.val.length() == block_bytes {
      last_bench_frame.val
    } else {
      enc.encode_block_s16(pcm, block_bytes)
    }
    let dec = @lc3.MultiChannelDecoder::new(dt, sr, ch)
    let out : FixedArray[Int32] = FixedArray::make(ns * ch, 0)
    let mut sum = 0
    for _f = 0; _f < nframes; _f = _f + 1 {
      let plc = dec.decode_block_s16(frame, out)
      sum += plc + out[0]
    }
    sum
  } catch {
    _ => -1
  }
}

///|
#export_name("lc3_demo_bench_resample")
pub fn lc3_demo_bench_resample(
  in_hz : Int32,
  out_hz : Int32,
  ch : Int32,
  frames_per_chunk : Int32,
  nchunks : Int32,
) -> Int32 {
  try {
    let chunk : FixedArray[Double] = FixedArray::make(
      frames_per_chunk * ch,
      0.0,
    )
    let pi = 3.14159265358979323846
    for i = 0; i < frames_per_chunk; i = i + 1 {
      let v = 0.5 *
        @math.sin(2.0 * pi * 440.0 * i.to_double() / in_hz.to_double())
      for c = 0; c < ch; c = c + 1 {
        chunk[i * ch + c] = v
      }
    }
    let mut total_out = 0
    for _k = 0; _k < nchunks; _k = _k + 1 {
      let out = @lc3.resample_pcm_f64(chunk, ch, in_hz, out_hz)
      total_out += out.length()
    }
    total_out
  } catch {
    _ => -1
  }
}
