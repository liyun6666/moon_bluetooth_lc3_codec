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
// Ported and adapted to MoonBit from google/liblc3 (include/lc3.h, src/common.h).

///|
/// Core types, frame geometry, and error definitions for the Bluetooth LE Audio
/// Low Complexity Communication Codec (LC3, Bluetooth Spec v1.0 / ETSI TS 103 634).

///|
/// Minimum and maximum standard LC3 frame sizes in bytes (non-HR mode).
pub const LC3_MIN_FRAME_BYTES : Int32 = 20

///|
pub const LC3_MAX_FRAME_BYTES : Int32 = 400

///|
/// Maximum number of SNS spectral bands.
pub const LC3_MAX_BANDS : Int32 = 64

///|
/// Maximum number of channels supported in a multi-channel frame block.
pub const LC3_MAX_CHANNELS : Int32 = 8

///|
/// LC3 / LC3plus frame duration.
/// Standard Bluetooth LE Audio LC3 uses `Dt7m5` (7.5 ms) and `Dt10m` (10 ms).
/// LC3plus additionally defines `Dt2m5` (2.5 ms) and `Dt5m` (5 ms).
pub(all) enum FrameDuration {
  Dt2m5
  Dt5m
  Dt7m5
  Dt10m
}

///|
pub impl Eq for FrameDuration with fn equal(self, other) {
  match (self, other) {
    (Dt2m5, Dt2m5) | (Dt5m, Dt5m) | (Dt7m5, Dt7m5) | (Dt10m, Dt10m) => true
    _ => false
  }
}

///|
pub impl @debug.Debug for FrameDuration with fn to_repr(self) {
  let name = match self {
    Dt2m5 => "Dt2m5"
    Dt5m => "Dt5m"
    Dt7m5 => "Dt7m5"
    Dt10m => "Dt10m"
  }
  @debug.Repr::ctor(name, [])
}

///|
pub extend FrameDuration with Eq::{equal, not_equal}

///|
pub extend FrameDuration with @debug.Debug::{to_repr}

///|
/// LC3 core sampling rate (non-HR mode: 8 kHz to 48 kHz).
pub(all) enum SampleRate {
  Sr8k
  Sr16k
  Sr24k
  Sr32k
  Sr48k
}

///|
pub impl Eq for SampleRate with fn equal(self, other) {
  match (self, other) {
    (Sr8k, Sr8k)
    | (Sr16k, Sr16k)
    | (Sr24k, Sr24k)
    | (Sr32k, Sr32k)
    | (Sr48k, Sr48k) => true
    _ => false
  }
}

///|
pub impl @debug.Debug for SampleRate with fn to_repr(self) {
  let name = match self {
    Sr8k => "Sr8k"
    Sr16k => "Sr16k"
    Sr24k => "Sr24k"
    Sr32k => "Sr32k"
    Sr48k => "Sr48k"
  }
  @debug.Repr::ctor(name, [])
}

///|
pub extend SampleRate with Eq::{equal, not_equal}

///|
pub extend SampleRate with @debug.Debug::{to_repr}

///|
/// Coded audio bandwidth signalled in each LC3 frame header.
pub(all) enum Bandwidth {
  Nb
  Wb
  Sswb
  Swb
  Fb
}

///|
pub impl Eq for Bandwidth with fn equal(self, other) {
  match (self, other) {
    (Nb, Nb) | (Wb, Wb) | (Sswb, Sswb) | (Swb, Swb) | (Fb, Fb) => true
    _ => false
  }
}

///|
pub impl @debug.Debug for Bandwidth with fn to_repr(self) {
  let name = match self {
    Nb => "Nb"
    Wb => "Wb"
    Sswb => "Sswb"
    Swb => "Swb"
    Fb => "Fb"
  }
  @debug.Repr::ctor(name, [])
}

///|
pub extend Bandwidth with Eq::{equal, not_equal}

///|
pub extend Bandwidth with @debug.Debug::{to_repr}

///|
/// Status returned after decoding a single LC3 frame.
pub(all) enum DecodeStatus {
  /// Frame decoded cleanly from valid bitstream bytes.
  Ok
  /// Packet Loss Concealment (PLC) was invoked (missing frame or corrupted bitstream).
  PlcConcealed
}

///|
pub impl Eq for DecodeStatus with fn equal(self, other) {
  match (self, other) {
    (Ok, Ok) | (PlcConcealed, PlcConcealed) => true
    _ => false
  }
}

///|
pub impl @debug.Debug for DecodeStatus with fn to_repr(self) {
  let name = match self {
    Ok => "Ok"
    PlcConcealed => "PlcConcealed"
  }
  @debug.Repr::ctor(name, [])
}

///|
pub extend DecodeStatus with Eq::{equal, not_equal}

///|
pub extend DecodeStatus with @debug.Debug::{to_repr}

///|
/// Errors raised by LC3 configuration, decoding, or container parsing APIs.
pub(all) suberror Lc3Error {
  InvalidFrameDuration(Int32)
  InvalidSampleRate(Int32)
  InvalidUpsampleRate(Int32, Int32)
  InvalidChannelCount(Int32)
  InvalidFrameBytes(Int32)
  InvalidContainer(String)
}

///|
pub impl Eq for Lc3Error with fn equal(self, other) {
  match (self, other) {
    (InvalidFrameDuration(a), InvalidFrameDuration(b)) => a == b
    (InvalidSampleRate(a), InvalidSampleRate(b)) => a == b
    (InvalidUpsampleRate(a1, a2), InvalidUpsampleRate(b1, b2)) =>
      a1 == b1 && a2 == b2
    (InvalidChannelCount(a), InvalidChannelCount(b)) => a == b
    (InvalidFrameBytes(a), InvalidFrameBytes(b)) => a == b
    (InvalidContainer(a), InvalidContainer(b)) => a == b
    _ => false
  }
}

///|
pub impl @debug.Debug for Lc3Error with fn to_repr(self) {
  match self {
    InvalidFrameDuration(v) =>
      @debug.Repr::ctor("InvalidFrameDuration", [(None, @debug.Repr(v))])
    InvalidSampleRate(v) =>
      @debug.Repr::ctor("InvalidSampleRate", [(None, @debug.Repr(v))])
    InvalidUpsampleRate(a, b) =>
      @debug.Repr::ctor("InvalidUpsampleRate", [
        (None, @debug.Repr(a)),
        (None, @debug.Repr(b)),
      ])
    InvalidChannelCount(v) =>
      @debug.Repr::ctor("InvalidChannelCount", [(None, @debug.Repr(v))])
    InvalidFrameBytes(v) =>
      @debug.Repr::ctor("InvalidFrameBytes", [(None, @debug.Repr(v))])
    InvalidContainer(s) =>
      @debug.Repr::ctor("InvalidContainer", [(None, @debug.Repr(s))])
  }
}

///|
pub extend Lc3Error with Eq::{equal, not_equal}

///|
pub extend Lc3Error with @debug.Debug::{to_repr}

///|
/// Convert a frame duration in microseconds (2500, 5000, 7500, 10000) to `FrameDuration`.
pub fn FrameDuration::from_us(us : Int32) -> FrameDuration raise Lc3Error {
  match us {
    2500 => Dt2m5
    5000 => Dt5m
    7500 => Dt7m5
    10000 => Dt10m
    _ => raise InvalidFrameDuration(us)
  }
}

///|
/// Return the frame duration in microseconds.
pub fn FrameDuration::to_us(self : FrameDuration) -> Int32 {
  match self {
    Dt2m5 => 2500
    Dt5m => 5000
    Dt7m5 => 7500
    Dt10m => 10000
  }
}

///|
fn FrameDuration::index(self : FrameDuration) -> Int32 {
  match self {
    Dt2m5 => 0
    Dt5m => 1
    Dt7m5 => 2
    Dt10m => 3
  }
}

///|
/// Convert a sample rate in Hz (8000, 16000, 24000, 32000, 48000) to `SampleRate`.
pub fn SampleRate::from_hz(hz : Int32) -> SampleRate raise Lc3Error {
  match hz {
    8000 => Sr8k
    16000 => Sr16k
    24000 => Sr24k
    32000 => Sr32k
    48000 => Sr48k
    _ => raise InvalidSampleRate(hz)
  }
}

///|
/// Return the sample rate in Hz.
pub fn SampleRate::to_hz(self : SampleRate) -> Int32 {
  match self {
    Sr8k => 8000
    Sr16k => 16000
    Sr24k => 24000
    Sr32k => 32000
    Sr48k => 48000
  }
}

///|
fn SampleRate::index(self : SampleRate) -> Int32 {
  match self {
    Sr8k => 0
    Sr16k => 1
    Sr24k => 2
    Sr32k => 3
    Sr48k => 4
  }
}

///|

///|
pub fn Bandwidth::from_index(idx : Int32) -> Bandwidth {
  match idx {
    0 => Nb
    1 => Wb
    2 => Sswb
    3 => Swb
    _ => Fb
  }
}

///|
pub fn Bandwidth::index(self : Bandwidth) -> Int32 {
  match self {
    Nb => 0
    Wb => 1
    Sswb => 2
    Swb => 3
    Fb => 4
  }
}

///|
pub fn Bandwidth::to_srate(self : Bandwidth) -> SampleRate {
  match self {
    Nb => Sr8k
    Wb => Sr16k
    Sswb => Sr24k
    Swb => Sr32k
    Fb => Sr48k
  }
}

///|
/// Base sample counts per 2.5 ms for 8/16/24/32/48 kHz.
let ns_2m5_table : FixedArray[Int32] = [20, 40, 60, 80, 120]

///|
/// Encoded MDCT bin counts per 2.5 ms (capped at 20 kHz for 48 kHz LC3).
let ne_2m5_table : FixedArray[Int32] = [20, 40, 60, 80, 100]

///|
/// Sample counts per 4 ms for 8/16/24/32/48 kHz (used by 7.5 ms MDCT overlap and LTPF).
let ns_4m_table : FixedArray[Int32] = [32, 64, 96, 128, 192]

///|
/// Number of PCM samples per frame (`NS`).
pub fn frame_samples(dt : FrameDuration, sr : SampleRate) -> Int32 {
  ns_2m5_table[sr.index()] * (1 + dt.index())
}

///|
/// Number of encoded MDCT spectral coefficients (`NE`).
/// For 48 kHz non-HR LC3, bandwidth is capped at 20 kHz (e.g. 400 bins for 10 ms).
pub fn encoded_bins(dt : FrameDuration, sr : SampleRate) -> Int32 {
  ne_2m5_table[sr.index()] * (1 + dt.index())
}

///|
/// Number of MDCT overlap-add delayed samples (`ND`).
///
/// # Example
/// ```mbt check
/// test {
///   assert_eq(@moon_bluetooth_lc3_codec.mdct_delay_samples(Dt10m, Sr16k), 100)
///   assert_eq(@moon_bluetooth_lc3_codec.history_samples(Dt10m, Sr16k), 320)
/// }
/// ```
pub fn mdct_delay_samples(dt : FrameDuration, sr : SampleRate) -> Int32 {
  let overlap = match dt {
    Dt7m5 => ns_4m_table[sr.index()]
    _ => ns_2m5_table[sr.index()]
  }
  (frame_samples(dt, sr) + overlap) >> 1
}

///|
/// Number of LTPF history samples (`NH`, 18 ms aligned up to frame size).
pub fn history_samples(dt : FrameDuration, sr : SampleRate) -> Int32 {
  let factor = match dt {
    Dt7m5 => 9
    _ => 8
  }
  factor * ns_2m5_table[sr.index()]
}

///|
/// Algorithmic codec delay in PCM samples (`2 * ND - NS`).
pub fn delay_samples(dt : FrameDuration, sr : SampleRate) -> Int32 {
  2 * mdct_delay_samples(dt, sr) - frame_samples(dt, sr)
}

///|
/// Return the number of bytes for a single-channel frame at `bitrate` bps.
pub fn frame_bytes(dt : FrameDuration, bitrate : Int32) -> Int32 {
  frame_block_bytes(dt, 1, bitrate)
}

///|
/// Return the number of bytes for a multi-channel frame block at aggregate `bitrate` bps.
pub fn frame_block_bytes(
  dt : FrameDuration,
  nchannels : Int32,
  bitrate : Int32,
) -> Int32 {
  let ch = if nchannels < 1 {
    1
  } else if nchannels > LC3_MAX_CHANNELS {
    LC3_MAX_CHANNELS
  } else {
    nchannels
  }
  let br = if bitrate < 0 {
    0
  } else if bitrate > 8 * 672000 {
    8 * 672000
  } else {
    bitrate
  }
  let raw = (br.to_int64() * (1 + dt.index()).to_int64() / 3200L).to_int()
  let min_b = ch * LC3_MIN_FRAME_BYTES
  let max_b = ch * LC3_MAX_FRAME_BYTES
  if raw < min_b {
    min_b
  } else if raw > max_b {
    max_b
  } else {
    raw
  }
}

///|
/// Resolve ceiled bitrate (bps) from frame or frame-block byte size.
pub fn resolve_bitrate(dt : FrameDuration, nbytes : Int32) -> Int32 {
  if nbytes <= 0 {
    return 0
  }
  let d = dt.index()
  ((nbytes.to_int64() * 3200L + d.to_int64()) / (1 + d).to_int64()).to_int()
}

///|
/// Clamp integer `v` into `[lo, hi]`.
fn clip_int(v : Int32, lo : Int32, hi : Int32) -> Int32 {
  if v < lo {
    lo
  } else if v > hi {
    hi
  } else {
    v
  }
}

///|
/// Signed 16-bit PCM saturation.
pub fn sat16(v : Int32) -> Int32 {
  clip_int(v, -32768, 32767)
}

///|
/// Validate that `ns` samples accessed at `offset + i * stride` fit inside a
/// buffer of length `buf_len` without negative indices, non-positive stride,
/// or `Int32` overflow.
fn check_pcm_bounds(
  buf_len : Int32,
  ns : Int32,
  offset : Int32,
  stride : Int32,
  label : String,
) -> Unit raise Lc3Error {
  if ns < 0 || offset < 0 || stride < 1 || buf_len < 0 {
    raise InvalidContainer("\{label}: invalid buffer offset/stride")
  }
  if ns == 0 {
    return
  }
  if offset >= buf_len {
    raise InvalidContainer("\{label}: buffer offset out of bounds")
  }
  let span = (ns - 1).to_int64() * stride.to_int64()
  if span > (buf_len - 1 - offset).to_int64() {
    raise InvalidContainer("\{label}: buffer too short for frame samples")
  }
}

///|
/// Signed 24-bit PCM saturation.
pub fn sat24(v : Int32) -> Int32 {
  clip_int(v, -8388608, 8388607)
}
