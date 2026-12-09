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
//
// Ported and adapted to MoonBit from google/liblc3 (tools/lc3bin.c).

///|
/// Standard `.lc3` binary bitstream container (Bluetooth SIG / liblc3 `0xCC1C` format).

///|
pub const LC3_FILE_MAGIC : Int32 = 0xCC1C

///|
/// Parsed metadata header from a standard `.lc3` binary file.
pub struct Lc3Header {
  frame_duration : FrameDuration
  sample_rate : SampleRate
  bitrate : Int32
  channels : Int32
  total_samples : Int32
  hrmode : Bool
}

///|
pub impl Eq for Lc3Header with fn equal(self, other) {
  self.frame_duration == other.frame_duration &&
  self.sample_rate == other.sample_rate &&
  self.bitrate == other.bitrate &&
  self.channels == other.channels &&
  self.total_samples == other.total_samples &&
  self.hrmode == other.hrmode
}

///|
pub impl @debug.Debug for Lc3Header with fn to_repr(self) {
  @debug.Repr::record({
    "frame_duration": @debug.Repr(self.frame_duration),
    "sample_rate": @debug.Repr(self.sample_rate),
    "bitrate": @debug.Repr(self.bitrate),
    "channels": @debug.Repr(self.channels),
    "total_samples": @debug.Repr(self.total_samples),
    "hrmode": @debug.Repr(self.hrmode),
  })
}

///|
pub extend Lc3Header with Eq::{equal, not_equal}

///|
pub extend Lc3Header with @debug.Debug::{to_repr}

///|
/// Parsed `.lc3` container holding header metadata and concatenated per-frame channel blocks.
pub struct Lc3File {
  header : Lc3Header
  frames : Array[Bytes]
}

///|
fn read_u16_le(data : Bytes, off : Int32) -> Int32 {
  data[off].to_int() | (data[off + 1].to_int() << 8)
}

///|
/// Parse a standard `.lc3` binary container buffer (`0xCC1C` header + framed blocks).
pub fn Lc3File::parse(data : Bytes) -> Lc3File raise Lc3Error {
  if data.length() < 18 {
    raise InvalidContainer("LC3 file shorter than 18-byte header")
  }
  let file_id = read_u16_le(data, 0)
  if file_id != LC3_FILE_MAGIC {
    raise InvalidContainer("Invalid LC3 magic header (expected 0xCC1C)")
  }
  let header_size = read_u16_le(data, 2)
  if header_size < 18 || header_size > data.length() {
    raise InvalidContainer("Invalid LC3 header size")
  }
  let srate_hz = read_u16_le(data, 4) * 100
  let bitrate = read_u16_le(data, 6) * 100
  let channels = read_u16_le(data, 8)
  let frame_us = read_u16_le(data, 10) * 10
  let epmode = read_u16_le(data, 12)
  let nsamples_lo = read_u16_le(data, 14)
  let nsamples_hi = read_u16_le(data, 16)
  let total_samples = nsamples_lo | (nsamples_hi << 16)
  if epmode != 0 {
    raise InvalidContainer("Error-protected (epmode) LC3 files are unsupported")
  }
  let hrmode = if header_size >= 20 {
    read_u16_le(data, 18) != 0
  } else {
    false
  }
  if hrmode {
    raise InvalidContainer(
      "LC3plus High-Resolution mode is not enabled in 0.1.0",
    )
  }
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  let frame_duration = FrameDuration::from_us(frame_us)
  let sample_rate = SampleRate::from_hz(srate_hz)
  let frames : Array[Bytes] = []
  let mut pos = header_size
  let max_block = channels * LC3_MAX_FRAME_BYTES
  while pos + 2 <= data.length() {
    let nbytes = read_u16_le(data, pos)
    pos += 2
    if nbytes > max_block || pos + nbytes > data.length() {
      raise InvalidContainer("Truncated or oversized LC3 frame block")
    }
    let slice = Bytes::makei(nbytes, fn(i) { data[pos + i] })
    frames.push(slice)
    pos += nbytes
  }
  let header : Lc3Header = {
    frame_duration,
    sample_rate,
    bitrate,
    channels,
    total_samples,
    hrmode,
  }
  { header, frames, }
}

///|
/// Decode all frames in this `.lc3` container into delay-compensated interleaved S16 PCM.
///
/// Returns `(pcm_samples, output_sample_rate_hz, plc_channel_count)`.
pub fn Lc3File::decode_pcm_s16(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> (FixedArray[Int32], Int32, Int32) raise Lc3Error {
  let hdr = self.header
  let out_sr = match sr_pcm {
    Some(s) => s
    None => hdr.sample_rate
  }
  let mdec = MultiChannelDecoder::new(
    hdr.frame_duration,
    hdr.sample_rate,
    hdr.channels,
    sr_pcm=out_sr,
  )
  let frame_s = mdec.frame_samples()
  let delay_s = mdec.delay_samples()
  let pcm_samples = if out_sr == hdr.sample_rate {
    hdr.total_samples
  } else {
    (hdr.total_samples.to_int64() *
    out_sr.to_hz().to_int64() /
    hdr.sample_rate.to_hz().to_int64()).to_int()
  }
  let encode_samples = pcm_samples + delay_s
  let out : FixedArray[Int32] = FixedArray::make(pcm_samples * hdr.channels, 0)
  let frame_pcm : FixedArray[Int32] = FixedArray::make(
    frame_s * hdr.channels,
    0,
  )
  let mut out_written = 0
  let mut plc_total = 0
  let mut i = 0
  while i * frame_s < encode_samples {
    if i < self.frames.length() && self.frames[i].length() > 0 {
      plc_total += mdec.decode_block_s16(self.frames[i], frame_pcm)
    } else {
      for k = 0; k < frame_pcm.length(); k = k + 1 {
        frame_pcm[k] = 0
      }
    }
    let pcm_offset = if i > 0 { 0 } else { encode_samples - pcm_samples }
    let avail = frame_s - pcm_offset
    let remain = encode_samples - i * frame_s - pcm_offset
    let nwrite = if avail < remain { avail } else { remain }
    for s = 0; s < nwrite; s = s + 1 {
      let src_base = (pcm_offset + s) * hdr.channels
      let dst_base = (out_written + s) * hdr.channels
      for ch = 0; ch < hdr.channels; ch = ch + 1 {
        out[dst_base + ch] = frame_pcm[src_base + ch]
      }
    }
    out_written += nwrite
    i += 1
  }
  (out, out_sr.to_hz(), plc_total)
}

///|
/// Decode this `.lc3` file directly into a standard 16-bit PCM RIFF/WAVE byte buffer.
pub fn Lc3File::decode_to_wav(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> Bytes raise Lc3Error {
  let (pcm, out_hz, _plc) = match sr_pcm {
    Some(s) => self.decode_pcm_s16(sr_pcm=s)
    None => self.decode_pcm_s16()
  }
  encode_wav_s16(pcm, out_hz, self.header.channels)
}
