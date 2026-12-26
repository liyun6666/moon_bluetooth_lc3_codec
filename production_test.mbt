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
test "Windowed-sinc resampler achieves >75 dB SNR on 44.1k<->48k stereo and >60 dB anti-alias rejection" {
  let pi = 3.14159265358979323846
  let n44 = 4410 // 100 ms @ 44.1 kHz stereo
  let stereo44 : FixedArray[Double] = FixedArray::make(n44 * 2, 0.0)
  for i = 0; i < n44; i = i + 1 {
    let t = i.to_double() / 44100.0
    stereo44[2 * i] = 0.7 * @math.sin(2.0 * pi * 997.0 * t)
    stereo44[2 * i + 1] = 0.5 * @math.cos(2.0 * pi * 1840.0 * t)
  }
  let up48 = @moon_bluetooth_lc3_codec.resample_pcm_f64(
    stereo44, 2, 44100, 48000,
  )
  assert_eq(up48.length(), 4800 * 2)
  let back44 = @moon_bluetooth_lc3_codec.resample_pcm_f64(up48, 2, 48000, 44100)
  assert_eq(back44.length(), n44 * 2)
  // Measure interior SNR (excluding 32-sample filter edge transient)
  let mut sig_e = 0.0
  let mut err_e = 0.0
  for i = 64; i < n44 - 64; i = i + 1 {
    for c = 0; c < 2; c = c + 1 {
      let r = stereo44[2 * i + c]
      let d = r - back44[2 * i + c]
      sig_e += r * r
      err_e += d * d
    }
  }
  let snr_db = 4.34294481903251827651 * @math.ln(sig_e / err_e)
  assert_true(snr_db > 75.0)

  // Anti-aliasing check: 19 kHz tone @ 48 kHz downsampled to 16 kHz (Nyquist 8 kHz)
  let n48 = 2400
  let hf48 : FixedArray[Double] = FixedArray::makei(n48, fn(i) {
    @math.sin(2.0 * pi * 19000.0 * i.to_double() / 48000.0)
  })
  let down16 = @moon_bluetooth_lc3_codec.resample_pcm_f64(hf48, 1, 48000, 16000)
  let mut leak_e = 0.0
  let mut cnt = 0
  for i = 40; i < down16.length() - 40; i = i + 1 {
    leak_e += down16[i] * down16[i]
    cnt += 1
  }
  let rms_leak = (leak_e / cnt.to_double()).sqrt()
  // Input RMS is 0.7071; > 60 dB attenuation means output RMS < 0.0007
  assert_true(rms_leak < 0.0005)
}

///|
test "Lc3File::from_wav_auto and decode_to_wav_rate support 44.1 kHz 24-bit and 22.05 kHz WAV transcoding" {
  let pi = 3.14159265358979323846
  let n44 = 2205 // 50 ms @ 44.1 kHz mono
  let pcm24 : FixedArray[Int32] = FixedArray::makei(n44, fn(i) {
    let t = i.to_double() / 44100.0
    @moon_bluetooth_lc3_codec.sat24(
      (3500000.0 * @math.sin(2.0 * pi * 440.0 * t)).to_int(),
    )
  })
  let wav44_in = @moon_bluetooth_lc3_codec.encode_wav_s24(pcm24, 44100, 1)
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav_auto(
    wav44_in,
    Dt10m,
    96000,
  )
  // 44.1 kHz automatically maps to Sr48k (2400 coded samples for 50 ms)
  assert_eq(lc3.header.sample_rate, Sr48k)
  assert_eq(lc3.header.total_samples, 2400)
  let wav44_out = lc3.decode_to_wav_rate(44100, bit_depth=24)
  let parsed = @moon_bluetooth_lc3_codec.parse_wav_s24(wav44_out)
  assert_eq(parsed.sample_rate, 44100)
  assert_eq(parsed.samples.length(), n44)
  let mut sig_e = 0.0
  let mut err_e = 0.0
  for i = 80; i < n44 - 80; i = i + 1 {
    let r = pcm24[i].to_double()
    let d = r - parsed.samples[i].to_double()
    sig_e += r * r
    err_e += d * d
  }
  let snr_db = 4.34294481903251827651 * @math.ln(sig_e / err_e)
  assert_true(snr_db > 28.0)
}

///|
test "StreamEncoder and StreamDecoder with 128-sample WebAudio chunks match Lc3File bit-for-bit" {
  let pi = 3.14159265358979323846
  // 17 WebAudio quanta of 128 stereo samples = 2176 samples/ch (not a multiple of 160)
  let n_per_ch = 17 * 128
  let full_pcm : FixedArray[Int32] = FixedArray::make(n_per_ch * 2, 0)
  for i = 0; i < n_per_ch; i = i + 1 {
    let t = i.to_double() / 16000.0
    full_pcm[2 * i] = @moon_bluetooth_lc3_codec.sat16(
      (11000.0 * @math.sin(2.0 * pi * 380.0 * t)).to_int(),
    )
    full_pcm[2 * i + 1] = @moon_bluetooth_lc3_codec.sat16(
      (9000.0 * @math.cos(2.0 * pi * 760.0 * t)).to_int(),
    )
  }
  let ref_file = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
    Dt10m,
    Sr16k,
    64000,
    2,
    full_pcm,
  )
  let (ref_dec, _, _) = ref_file.decode_pcm_s16()

  let senc = @moon_bluetooth_lc3_codec.StreamEncoder::new(
    Dt10m,
    Sr16k,
    2,
    64000,
  )
  let stream_frames : Array[Bytes] = []
  let quantum : FixedArray[Int32] = FixedArray::make(128 * 2, 0)
  for q = 0; q < 17; q = q + 1 {
    let base = q * 128 * 2
    for k = 0; k < 256; k = k + 1 {
      quantum[k] = full_pcm[base + k]
    }
    let emitted = senc.push_s16(quantum)
    for f in emitted {
      stream_frames.push(f)
    }
  }
  assert_eq(senc.total_input_samples(), n_per_ch)
  let hdr = senc.header()
  assert_eq(hdr, ref_file.header)
  let tail = senc.flush()
  for f in tail {
    stream_frames.push(f)
  }
  assert_eq(stream_frames.length(), ref_file.frames.length())
  for i = 0; i < stream_frames.length(); i = i + 1 {
    assert_eq(stream_frames[i], ref_file.frames[i])
  }

  let sdec = @moon_bluetooth_lc3_codec.StreamDecoder::new(
    Dt10m,
    Sr16k,
    2,
    total_samples=n_per_ch,
  )
  let out_chunks : Array[Int32] = []
  for f in stream_frames {
    let pcm_blk = sdec.push_frame_s16(f)
    for s in pcm_blk {
      out_chunks.push(s)
    }
  }
  assert_eq(sdec.decoded_samples(), n_per_ch)
  assert_eq(out_chunks.length(), ref_dec.length())
  for i = 0; i < ref_dec.length(); i = i + 1 {
    assert_eq(out_chunks[i], ref_dec[i])
  }
}

///|
test "StreamEncoder adaptive bitrate (ABR) switching and Dt2m5 delay trimming" {
  let senc = @moon_bluetooth_lc3_codec.StreamEncoder::new(Dt2m5, Sr8k, 1, 64000)
  let sdec = @moon_bluetooth_lc3_codec.StreamDecoder::new(
    Dt2m5,
    Sr8k,
    1,
    total_samples=140,
  )
  let chunk : FixedArray[Int32] = FixedArray::makei(70, fn(i) {
    (i % 20 - 10) * 900
  })
  let f1 = senc.push_s16(chunk)
  senc.set_bitrate(128000)
  let f2 = senc.push_s16(chunk)
  let f3 = senc.flush()
  assert_true(f1[0].length() < f2[0].length())
  let all : Array[Bytes] = []
  for b in f1 {
    all.push(b)
  }
  for b in f2 {
    all.push(b)
  }
  for b in f3 {
    all.push(b)
  }
  let mut total_out = 0
  for i = 0; i < all.length(); i = i + 1 {
    let blk = if i == 2 {
      sdec.push_plc_s16()
    } else {
      sdec.push_frame_s16(all[i])
    }
    total_out += blk.length()
  }
  assert_eq(total_out, 140)
  assert_eq(sdec.concealed_channels(), 1)
}

///|
test "probe_frame extracts bandwidth, gain, TNS orders, and accurate pitch Hz without synthesis" {
  let pi = 3.14159265358979323846
  let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let ns = enc.frame_samples()
  // Feed 4 consecutive voiced 200 Hz harmonic frames so LTPF pitch correlation locks on
  let pcm : FixedArray[Int32] = FixedArray::make(ns, 0)
  let mut last_frame = Bytes::make(0, b'\x00')
  for f = 0; f < 4; f = f + 1 {
    for i = 0; i < ns; i = i + 1 {
      let t = (f * ns + i).to_double() / 16000.0
      let s = 11000.0 * @math.sin(2.0 * pi * 200.0 * t) +
        6000.0 * @math.sin(2.0 * pi * 400.0 * t) +
        3500.0 * @math.sin(2.0 * pi * 600.0 * t)
      pcm[i] = @moon_bluetooth_lc3_codec.sat16(s.to_int())
    }
    last_frame = enc.encode_s16(pcm, 40)
  }
  let info = @moon_bluetooth_lc3_codec.probe_frame(last_frame, Dt10m, Sr16k)
  assert_eq(info.frame_bytes, 40)
  assert_eq(info.bandwidth, Wb)
  assert_eq(info.nyquist_hz, 8000)
  assert_true(info.global_gain_index >= 0 && info.global_gain_index <= 255)
  assert_true(info.pitch_present)
  assert_true(info.ltpf_active)
  assert_true(info.pitch_hz >= 195.0 && info.pitch_hz <= 205.0)
}
