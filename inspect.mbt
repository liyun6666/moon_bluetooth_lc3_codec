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
/// Zero-synthesis LC3 bitstream frame side-information dissector for BLE Audio
/// packet analyzers, SFU media routers, and voiced/pitch telemetry without
/// running spectral decoding, IMDCT, or LTPF synthesis.

///|
/// Parsed side-information metadata extracted from a single-channel LC3 frame.
#derive(Debug, Eq)
pub struct FrameSideInfo {
  frame_bytes : Int32
  bandwidth : Bandwidth
  nyquist_hz : Int32
  global_gain_index : Int32
  lsb_mode : Bool
  last_nonzero_tuple : Int32
  tns_lpc_weighting : Bool
  tns_orders : FixedArray[Int32]
  pitch_present : Bool
  ltpf_active : Bool
  pitch_index : Int32
  pitch_hz : Double
  sns_lf_cb : Int32
  sns_hf_cb : Int32
  sns_shape : Int32
  sns_gain : Int32
}

///|
fn bandwidth_nyquist_hz(bw : Bandwidth) -> Int32 {
  match bw {
    Nb => 4000
    Wb => 8000
    Sswb => 12000
    Swb => 16000
    Fb => 20000
  }
}

///|
fn ltpf_pitch_hz_from_index(p_idx : Int32) -> Double {
  let pitch_raw = if p_idx >= 440 {
    (p_idx - 283) << 2
  } else if p_idx >= 380 {
    (((p_idx >> 1) - 63) << 2) + ((p_idx & 1) << 1)
  } else {
    (((p_idx >> 2) + 32) << 2) + (p_idx & 3)
  }
  51200.0 / pitch_raw.to_double()
}

///|
/// Dissect and validate the side-information header of a single-channel LC3 frame
/// without decoding spectral lines or running IMDCT synthesis.
///
/// # Example
/// ```mbt check
/// test {
///   let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
///   let frame = enc.encode_s16(FixedArray::make(enc.frame_samples(), 0), 40)
///   let info = @moon_bluetooth_lc3_codec.probe_frame(frame, Dt10m, Sr16k)
///   assert_eq(info.frame_bytes, 40)
/// }
/// ```
pub fn probe_frame(
  frame : Bytes,
  dt : FrameDuration,
  sr : SampleRate,
  offset~ : Int32 = 0,
  len? : Int32,
) -> FrameSideInfo raise Lc3Error {
  let nbytes = match len {
    Some(n) => n
    None => frame.length() - offset
  }
  if nbytes < LC3_MIN_FRAME_BYTES ||
    nbytes > LC3_MAX_FRAME_BYTES ||
    offset < 0 ||
    offset > frame.length() - nbytes {
    raise InvalidFrameBytes(nbytes)
  }
  let bits = BitReader::new(frame, offset, nbytes)
  let bw = match bwdet_get_bw(bits, sr) {
    Some(b) => b
    None =>
      raise InvalidContainer(
        "probe_frame: invalid bandwidth code for stream sample rate",
      )
  }
  let spec = match spec_get_side(bits, dt, sr) {
    Some(s) => s
    None =>
      raise InvalidContainer("probe_frame: invalid spectral side information")
  }
  let tns = match tns_get_data(bits, dt, bw, nbytes) {
    Some(t) => t
    None => raise InvalidContainer("probe_frame: invalid TNS side information")
  }
  let pitch_present = bits.get_bit() != 0
  let sns = match sns_get_data(bits) {
    Some(s) => s
    None =>
      raise InvalidContainer("probe_frame: invalid SNS MPVQ codebook index")
  }
  let ltpf : LtpfData = if pitch_present {
    ltpf_get_data(bits)
  } else {
    { active: false, pitch_index: 0, }
  }
  if bits.get_bits_left() < 0 {
    raise InvalidContainer(
      "probe_frame: side information exceeds frame bit budget",
    )
  }
  let orders : FixedArray[Int32] = FixedArray::makei(tns.nfilters, fn(i) {
    tns.rc_order[i]
  })
  let pitch_hz = if pitch_present {
    ltpf_pitch_hz_from_index(ltpf.pitch_index)
  } else {
    0.0
  }
  {
    frame_bytes: nbytes,
    bandwidth: bw,
    nyquist_hz: bandwidth_nyquist_hz(bw),
    global_gain_index: spec.g_idx,
    lsb_mode: spec.lsb_mode,
    last_nonzero_tuple: spec.nq,
    tns_lpc_weighting: tns.lpc_weighting != 0,
    tns_orders: orders,
    pitch_present,
    ltpf_active: ltpf.active,
    pitch_index: ltpf.pitch_index,
    pitch_hz,
    sns_lf_cb: sns.lfcb,
    sns_hf_cb: sns.hfcb,
    sns_shape: sns.shape,
    sns_gain: sns.gain,
  }
}
