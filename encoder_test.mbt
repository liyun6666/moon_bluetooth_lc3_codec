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
test "Encoder validates sample rate pairing, frame size, and MultiChannelEncoder bounds" {
  let bad_down = Ok(
    @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr48k, sr_pcm=Sr16k),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_down is Err(InvalidUpsampleRate(48000, 16000)))
  let bad_ch = Ok(
    @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(Dt10m, Sr16k, 0),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_ch is Err(InvalidChannelCount(0)))
  let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let pcm : FixedArray[Int32] = FixedArray::make(enc.frame_samples(), 0)
  let too_small = Ok(enc.encode_s16(pcm, 10)) catch { e => Err(e) }
  assert_true(too_small is Err(InvalidFrameBytes(10)))
  let too_big = Ok(enc.encode_s16(pcm, 500)) catch { e => Err(e) }
  assert_true(too_big is Err(InvalidFrameBytes(500)))
  let bad_len = Ok(
    @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
      Dt10m,
      Sr16k,
      64000,
      2,
      FixedArray::make(101, 0),
    ),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_len is Err(InvalidContainer(_)))
}

///|
test "Encoder S16, S24, and Float64 inputs yield closely matching bitstreams and roundtrip SNR" {
  let pi = 3.14159265358979323846
  let dt : @moon_bluetooth_lc3_codec.FrameDuration = Dt10m
  let sr : @moon_bluetooth_lc3_codec.SampleRate = Sr16k
  let ns = @moon_bluetooth_lc3_codec.frame_samples(dt, sr)
  let enc16 = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
  let enc24 = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
  let encf = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
  let dec16 = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
  let dec24 = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
  let decf = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
  let pcm16 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let pcm24 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let pcmf : FixedArray[Double] = FixedArray::make(ns, 0.0)
  let out16 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let out24 : FixedArray[Int32] = FixedArray::make(ns, 0)
  let outf : FixedArray[Double] = FixedArray::make(ns, 0.0)
  for f = 0; f < 6; f = f + 1 {
    for i = 0; i < ns; i = i + 1 {
      let t = (f * ns + i).to_double() / 16000.0
      let v = (14000.0 * @math.sin(2.0 * pi * 620.0 * t) +
      5000.0 * @math.cos(2.0 * pi * 1850.0 * t)).to_int()
      let s16 = @moon_bluetooth_lc3_codec.sat16(v)
      pcm16[i] = s16
      pcm24[i] = s16 << 8
      pcmf[i] = s16.to_double() / 32768.0
    }
    let b16 = enc16.encode_s16(pcm16, 40)
    let b24 = enc24.encode_s24(pcm24, 40)
    let bf = encf.encode_f64(pcmf, 40)
    assert_eq(b16.length(), 40)
    assert_eq(b16, b24)
    assert_eq(b16, bf)
    assert_eq(dec16.decode_s16(b16, out16), Ok)
    assert_eq(dec24.decode_s24(b24, out24), Ok)
    assert_eq(decf.decode_f64(bf, outf), Ok)
    for i = 0; i < ns; i = i + 1 {
      assert_true(((out24[i] >> 8) - out16[i]).abs() <= 1)
      let sf = (outf[i] * 32768.0).round().to_int()
      assert_true((sf - out16[i]).abs() <= 1)
    }
  }
}

///|
test "Encoder and Decoder roundtrip LC3plus 2.5 ms and 5 ms frames and disable_ltpf" {
  let pi = 3.14159265358979323846
  let dts : FixedArray[@moon_bluetooth_lc3_codec.FrameDuration] = [Dt2m5, Dt5m]
  for dt in dts {
    let sr : @moon_bluetooth_lc3_codec.SampleRate = Sr48k
    let ns = @moon_bluetooth_lc3_codec.frame_samples(dt, sr)
    let nbytes = @moon_bluetooth_lc3_codec.frame_bytes(dt, 128000)
    let enc = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
    enc.disable_ltpf()
    let dec = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
    let delay = enc.delay_samples()
    let nframes = 8
    let src : FixedArray[Int32] = FixedArray::make(ns * nframes, 0)
    let dst : FixedArray[Int32] = FixedArray::make(ns * nframes, 0)
    for i = 0; i < src.length(); i = i + 1 {
      let t = i.to_double() / 48000.0
      src[i] = (12000.0 * @math.sin(2.0 * pi * 1000.0 * t)).to_int()
    }
    let f_out : FixedArray[Int32] = FixedArray::make(ns, 0)
    for f = 0; f < nframes; f = f + 1 {
      let frame = enc.encode_s16(src, nbytes, offset=f * ns)
      assert_eq(frame.length(), nbytes)
      assert_eq(dec.decode_s16(frame, f_out), Ok)
      for i = 0; i < ns; i = i + 1 {
        dst[f * ns + i] = f_out[i]
      }
    }
    let mut sig_e = 0.0
    let mut err_e = 0.0
    for i = delay + ns; i < src.length() - ns; i = i + 1 {
      let r = src[i - delay].to_double()
      let d = r - dst[i].to_double()
      sig_e += r * r
      err_e += d * d
    }
    let snr = 4.34294481903251827651 * @math.ln(sig_e / err_e)
    assert_true(snr >= 20.0)
  }
}

///|
test "MultiChannelEncoder and Decoder support 4-channel interleaved roundtrip" {
  let dt : @moon_bluetooth_lc3_codec.FrameDuration = Dt10m
  let sr : @moon_bluetooth_lc3_codec.SampleRate = Sr16k
  let ch = 4
  let ns = @moon_bluetooth_lc3_codec.frame_samples(dt, sr)
  let pi = 3.14159265358979323846
  let nframes = 6
  let pcm : FixedArray[Int32] = FixedArray::make(ns * nframes * ch, 0)
  let freqs : FixedArray[Double] = [330.0, 550.0, 880.0, 1400.0]
  for i = 0; i < ns * nframes; i = i + 1 {
    let t = i.to_double() / 16000.0
    for c = 0; c < ch; c = c + 1 {
      pcm[i * ch + c] = (10000.0 * @math.sin(2.0 * pi * freqs[c] * t)).to_int()
    }
  }
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
    dt, sr, 128000, ch, pcm,
  )
  let parsed = @moon_bluetooth_lc3_codec.Lc3File::parse(lc3.to_bytes())
  assert_eq(parsed.header.channels, 4)
  assert_eq(parsed.header.total_samples, ns * nframes)
  let (decoded, out_hz, plc_cnt) = parsed.decode_pcm_s16()
  assert_eq(out_hz, 16000)
  assert_eq(plc_cnt, 0)
  assert_eq(decoded.length(), pcm.length())
  for c = 0; c < ch; c = c + 1 {
    let mut sig_e = 0.0
    let mut err_e = 0.0
    for i = ns; i < ns * (nframes - 1); i = i + 1 {
      let r = pcm[i * ch + c].to_double()
      let d = r - decoded[i * ch + c].to_double()
      sig_e += r * r
      err_e += d * d
    }
    let snr = 4.34294481903251827651 * @math.ln(sig_e / err_e)
    assert_true(snr >= 18.0)
    // Verify per-channel isolation matches an independent mono LC3 encode/decode
    let mono_pcm : FixedArray[Int32] = FixedArray::make(ns * nframes, 0)
    for i = 0; i < ns * nframes; i = i + 1 {
      mono_pcm[i] = pcm[i * ch + c]
    }
    let mono_lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
      dt, sr, 32000, 1, mono_pcm,
    )
    let (mono_dec, _, _) = mono_lc3.decode_pcm_s16()
    for i = 0; i < ns * nframes; i = i + 1 {
      assert_eq(decoded[i * ch + c], mono_dec[i])
    }
  }
}
