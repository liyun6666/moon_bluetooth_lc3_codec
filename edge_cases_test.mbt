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
test "All 20 (dt, sr) configurations encode and decode cleanly at min and typical rates" {
  let dts : FixedArray[@moon_bluetooth_lc3_codec.FrameDuration] = [
    Dt2m5,
    Dt5m,
    Dt7m5,
    Dt10m,
  ]
  let srs : FixedArray[@moon_bluetooth_lc3_codec.SampleRate] = [
    Sr8k,
    Sr16k,
    Sr24k,
    Sr32k,
    Sr48k,
  ]
  let pi = 3.14159265358979323846
  for dt in dts {
    for sr in srs {
      let ns = @moon_bluetooth_lc3_codec.frame_samples(dt, sr)
      let sizes : FixedArray[Int32] = [20, 80, 400]
      for nbytes in sizes {
        let enc = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
        let dec = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
        let pcm : FixedArray[Int32] = FixedArray::make(ns, 0)
        let out : FixedArray[Int32] = FixedArray::make(ns, 0)
        let sr_f = sr.to_hz().to_double()
        for f = 0; f < 4; f = f + 1 {
          for i = 0; i < ns; i = i + 1 {
            let t = (f * ns + i).to_double() / sr_f
            pcm[i] = @moon_bluetooth_lc3_codec.sat16(
              (12000.0 * @math.sin(2.0 * pi * 600.0 * t)).to_int(),
            )
          }
          let frame = enc.encode_s16(pcm, nbytes)
          assert_eq(frame.length(), nbytes)
          assert_eq(dec.decode_s16(frame, out), Ok)
        }
      }
    }
  }
}

///|
test "Full-scale square wave and NaN/out-of-range float inputs encode and decode safely" {
  let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr48k)
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr48k)
  let ns = enc.frame_samples()
  let sq : FixedArray[Int32] = FixedArray::makei(ns, fn(i) {
    if i % 8 < 4 {
      32767
    } else {
      -32768
    }
  })
  let out : FixedArray[Int32] = FixedArray::make(ns, 0)
  for _f = 0; _f < 6; _f = _f + 1 {
    let frame = enc.encode_s16(sq, 120)
    assert_eq(dec.decode_s16(frame, out), Ok)
  }
  let enc_f = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let dec_f = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns16 = enc_f.frame_samples()
  let bad_f : FixedArray[Double] = FixedArray::makei(ns16, fn(i) {
    match i % 4 {
      0 => 0.0 / 0.0
      1 => 10.0
      2 => -10.0
      _ => 0.25
    }
  })
  let out_f : FixedArray[Double] = FixedArray::make(ns16, 0.0)
  let frame_f = enc_f.encode_f64(bad_f, 40)
  assert_eq(dec_f.decode_f64(frame_f, out_f), Ok)
  for i = 0; i < ns16; i = i + 1 {
    assert_true(!out_f[i].is_nan())
    assert_true(out_f[i] >= -1.0 && out_f[i] <= 1.0)
  }
}

///|
test "Decoder survives malformed and pseudo-random fuzz frames without panicking" {
  let sizes : FixedArray[Int32] = [20, 40, 400]
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let out : FixedArray[Int32] = FixedArray::make(dec.frame_samples(), 0)
  let fills : FixedArray[Byte] = [b'\x00', b'\xFF', b'\xAA', b'\x55']
  for sz in sizes {
    for fill in fills {
      let frame = Bytes::make(sz, fill)
      let st = dec.decode_s16(frame, out)
      assert_true(st == Ok || st == PlcConcealed)
    }
  }
  let mut seed = 0x12345678U
  for k = 0; k < 120; k = k + 1 {
    let sz = sizes[k % 3]
    let frame = Bytes::makei(sz, fn(_i) {
      seed = seed * 1664525U + 1013904223U
      ((seed >> 16) & 0xFFU).to_byte()
    })
    let st = dec.decode_s16(frame, out)
    assert_true(st == Ok || st == PlcConcealed)
  }
}

///|
test "Container, slice offset, and multi-channel bounds reject overflow and malformed inputs" {
  // WAV with negative uint32 chunk size (0xFFFFFFF0) must terminate with InvalidContainer
  let bad_wav : FixedArray[Byte] = FixedArray::make(44, b'\x00')
  bad_wav[0] = b'R'
  bad_wav[1] = b'I'
  bad_wav[2] = b'F'
  bad_wav[3] = b'F'
  bad_wav[8] = b'W'
  bad_wav[9] = b'A'
  bad_wav[10] = b'V'
  bad_wav[11] = b'E'
  bad_wav[12] = b'f'
  bad_wav[13] = b'm'
  bad_wav[14] = b't'
  bad_wav[15] = b' '
  bad_wav[16] = b'\xF0'
  bad_wav[17] = b'\xFF'
  bad_wav[18] = b'\xFF'
  bad_wav[19] = b'\xFF'
  let wav_res = Ok(
    @moon_bluetooth_lc3_codec.parse_wav_s16(Bytes::from_array(bad_wav)),
  ) catch {
    e => Err(e)
  }
  assert_true(wav_res is Err(InvalidContainer(_)))

  // WAV with channels=0 must fail cleanly
  let zero_ch_wav = @moon_bluetooth_lc3_codec.encode_wav_s16(
    FixedArray::make(16, 0),
    16000,
    0,
  )
  let zero_ch_res = Ok(@moon_bluetooth_lc3_codec.parse_wav_s16(zero_ch_wav)) catch {
    e => Err(e)
  }
  assert_true(zero_ch_res is Err(InvalidContainer(_)))

  // LC3 header with bit 31 set in total_samples must fail cleanly
  let bad_lc3 : FixedArray[Byte] = FixedArray::make(18, b'\x00')
  bad_lc3[0] = b'\x1C'
  bad_lc3[1] = b'\xCC'
  bad_lc3[2] = b'\x12' // header_size = 18
  bad_lc3[4] = b'\xA0' // 16000 Hz / 100
  bad_lc3[6] = b'\x40' // 32000 bps / 100
  bad_lc3[7] = b'\x01'
  bad_lc3[8] = b'\x01' // 1 ch
  bad_lc3[10] = b'\xE8' // 10000 us / 10 = 1000 = 0x03E8
  bad_lc3[11] = b'\x03'
  bad_lc3[17] = b'\x80' // total_samples = 0x80000000 (negative Int32)
  let lc3_res = Ok(
    @moon_bluetooth_lc3_codec.Lc3File::parse(Bytes::from_array(bad_lc3)),
  ) catch {
    e => Err(e)
  }
  assert_true(lc3_res is Err(InvalidContainer(_)))

  // LC3 upsample overflow: total_samples = 0x40000000 at 8 kHz -> 48 kHz overflows Int32
  let ov_lc3 : FixedArray[Byte] = FixedArray::make(18, b'\x00')
  ov_lc3[0] = b'\x1C'
  ov_lc3[1] = b'\xCC'
  ov_lc3[2] = b'\x12'
  ov_lc3[4] = b'\x50' // 8000 Hz / 100
  ov_lc3[8] = b'\x01'
  ov_lc3[10] = b'\xE8'
  ov_lc3[11] = b'\x03'
  ov_lc3[17] = b'\x40' // 0x40000000
  let parsed_ov = @moon_bluetooth_lc3_codec.Lc3File::parse(
    Bytes::from_array(ov_lc3),
  )
  let dec_ov = Ok(parsed_ov.decode_pcm_s16(sr_pcm=Sr48k)) catch { e => Err(e) }
  assert_true(dec_ov is Err(InvalidContainer(_)))

  // Decoder slice offset overflow (0x7FFFFFF0 + 40 wraps Int32)
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let out : FixedArray[Int32] = FixedArray::make(dec.frame_samples(), 0)
  let slice_res = Ok(
    dec.decode_s16_slice(Bytes::make(40, b'\x00'), 2147483632, 40, out),
  ) catch {
    e => Err(e)
  }
  assert_true(slice_res is Err(InvalidFrameBytes(40)))

  // MultiChannelEncoder / MultiChannelDecoder reject negative/undersized/oversized block_bytes
  let menc = @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(Dt10m, Sr16k, 2)
  let mdec = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt10m, Sr16k, 2)
  let mpcm : FixedArray[Int32] = FixedArray::make(menc.frame_samples() * 2, 0)
  let neg_enc = Ok(menc.encode_block_s16(mpcm, -1)) catch { e => Err(e) }
  assert_true(neg_enc is Err(InvalidFrameBytes(-1)))
  let short_dec = Ok(mdec.decode_block_s16(Bytes::make(10, b'\x00'), mpcm)) catch {
    e => Err(e)
  }
  assert_true(short_dec is Err(InvalidFrameBytes(10)))
}

///|
test "PCM offset/stride validation prevents OOB and leaves codec state intact" {
  let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns = enc.frame_samples()
  let pcm : FixedArray[Int32] = FixedArray::make(ns, 0)
  let pcm_f : FixedArray[Double] = FixedArray::make(ns, 0.0)
  let frame = Bytes::make(40, b'\x00')
  let out : FixedArray[Int32] = FixedArray::make(ns, 0)
  let out_f : FixedArray[Double] = FixedArray::make(ns, 0.0)
  // Negative offset, non-positive stride, too-short buffer, and stride overflow
  assert_true(
    (Ok(enc.encode_s16(pcm, 40, offset=-1)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(enc.encode_s16(pcm, 40, stride=0)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(enc.encode_s16(FixedArray::make(ns - 1, 0), 40)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(enc.encode_s24(pcm, 40, stride=2)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(enc.encode_f64(pcm_f, 40, offset=1)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(enc.encode_s16(pcm, 40, stride=2147483647)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(dec.decode_s16(frame, out, offset=-1)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(dec.decode_s16_slice(frame, 0, 40, out, stride=-2)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(dec.decode_s24(frame, FixedArray::make(ns - 1, 0))) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(dec.decode_f64(frame, out_f, offset=1)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  // State must match a fresh encoder after rejected calls (and bad nbytes)
  assert_true(
    (Ok(enc.encode_s16(pcm, 10)) catch { e => Err(e) })
    is Err(InvalidFrameBytes(10)),
  )
  let fresh_enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let sig : FixedArray[Int32] = FixedArray::makei(ns, fn(i) {
    i * 97 % 10000 - 5000
  })
  assert_eq(enc.encode_s16(sig, 40), fresh_enc.encode_s16(sig, 40))
  // Multi-channel short buffer rejected before mutating channel 0
  let menc = @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(Dt10m, Sr16k, 2)
  let mdec = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt10m, Sr16k, 2)
  assert_true(
    (Ok(menc.encode_block_s16(FixedArray::make(ns * 2 - 1, 0), 80)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(
      mdec.decode_block_s16(
        Bytes::make(80, b'\x00'),
        FixedArray::make(ns * 2 - 1, 0),
      ),
    ) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
}

///|
test "Strided fuzz suite across 4 (dt, sr) configs verifies guard slots and recovery" {
  let configs : FixedArray[
    (
      @moon_bluetooth_lc3_codec.FrameDuration,
      @moon_bluetooth_lc3_codec.SampleRate,
      Int32,
    ),
  ] = [
    (Dt2m5, Sr8k, 20),
    (Dt5m, Sr16k, 30),
    (Dt7m5, Sr24k, 60),
    (Dt10m, Sr48k, 120),
  ]
  let mut seed = 0xCAFEBABEU
  let next_u32 = fn() {
    seed = seed * 1664525U + 1013904223U
    seed
  }
  let sentinel = -777777
  for cfg in configs {
    let (dt, sr, nbytes) = cfg
    let enc = @moon_bluetooth_lc3_codec.Encoder::new(dt, sr)
    let dec = @moon_bluetooth_lc3_codec.Decoder::new(dt, sr)
    let ns = enc.frame_samples()
    for f = 0; f < 160; f = f + 1 {
      let stride = 1 + (next_u32() % 4U).reinterpret_as_int()
      let offset = (next_u32() % 5U).reinterpret_as_int()
      let total = offset + (ns - 1) * stride + 3
      let in_buf : FixedArray[Int32] = FixedArray::make(total, sentinel)
      let out_buf : FixedArray[Int32] = FixedArray::make(total, sentinel)
      for i = 0; i < ns; i = i + 1 {
        let s = (next_u32() % 65536U).reinterpret_as_int() - 32768
        in_buf[offset + i * stride] = s
      }
      let frame = enc.encode_s16(in_buf, nbytes, offset~, stride~)
      assert_eq(frame.length(), nbytes)
      let target = if f % 7 == 0 {
        // Flip one pseudo-random byte to test error handling / PLC recovery
        let idx = (next_u32() % nbytes.reinterpret_as_uint()).reinterpret_as_int()
        Bytes::makei(nbytes, fn(k) {
          if k == idx {
            (frame[k].to_int() ^ 0xA5).to_byte()
          } else {
            frame[k]
          }
        })
      } else {
        frame
      }
      let st = dec.decode_s16(target, out_buf, offset~, stride~)
      assert_true(st == Ok || st == PlcConcealed)
      // Verify untouched sentinel slots and S16 range of written slots
      for j = 0; j < total; j = j + 1 {
        let is_slot = j >= offset &&
          (j - offset) % stride == 0 &&
          (j - offset) / stride < ns
        if is_slot {
          assert_true(out_buf[j] >= -32768 && out_buf[j] <= 32767)
        } else {
          assert_eq(out_buf[j], sentinel)
        }
      }
    }
  }
}

///|
test "Symmetric Lc3File::from_wav, trailing EOF guard, S24/Float64 multi-channel, and PLC bounds" {
  // 1. Trailing 1-byte truncated EOF in Lc3File::parse must raise InvalidContainer
  let trunc_eof : FixedArray[Byte] = FixedArray::make(19, b'\x00')
  trunc_eof[0] = b'\x1C'
  trunc_eof[1] = b'\xCC'
  trunc_eof[2] = b'\x12'
  trunc_eof[4] = b'\xA0'
  trunc_eof[8] = b'\x01'
  trunc_eof[10] = b'\xE8'
  trunc_eof[11] = b'\x03'
  trunc_eof[18] = b'\x28' // lonely 1-byte length prefix at EOF
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.Lc3File::parse(Bytes::from_array(trunc_eof))) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )

  // 2. Lc3File::from_wav <-> decode_to_wav roundtrip (including 48 -> 16 kHz downsampling)
  let pi = 3.14159265358979323846
  let n48 = 480 * 4
  let pcm48 : FixedArray[Int32] = FixedArray::makei(n48, fn(i) {
    let t = i.to_double() / 48000.0
    @moon_bluetooth_lc3_codec.sat16(
      (11000.0 * @math.sin(2.0 * pi * 520.0 * t)).to_int(),
    )
  })
  let wav48 = @moon_bluetooth_lc3_codec.encode_wav_s16(pcm48, 48000, 1)
  let lc3_direct = @moon_bluetooth_lc3_codec.Lc3File::from_wav(
    wav48,
    Dt10m,
    96000,
  )
  assert_eq(lc3_direct.header.sample_rate, Sr48k)
  assert_eq(lc3_direct.header.total_samples, n48)
  let wav_rt = @moon_bluetooth_lc3_codec.parse_wav_s16(
    lc3_direct.decode_to_wav(),
  )
  assert_eq(wav_rt.sample_rate, 48000)
  assert_eq(wav_rt.samples.length(), n48)
  let lc3_down = @moon_bluetooth_lc3_codec.Lc3File::from_wav(
    wav48,
    Dt10m,
    32000,
    sr=Sr16k,
  )
  assert_eq(lc3_down.header.sample_rate, Sr16k)
  assert_eq(lc3_down.header.total_samples, 160 * 4)

  // 3. Single-channel PLC S16/S24/Float64 parity and bounds checks
  let dec16 = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let dec24 = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let decf = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns16 = dec16.frame_samples()
  let enc16 = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let seed_pcm : FixedArray[Int32] = FixedArray::makei(ns16, fn(i) {
    @moon_bluetooth_lc3_codec.sat16(
      (10000.0 * @math.sin(2.0 * pi * 440.0 * i.to_double() / 16000.0)).to_int(),
    )
  })
  let seed_frame = enc16.encode_s16(seed_pcm, 40)
  let b16 : FixedArray[Int32] = FixedArray::make(ns16, 0)
  let b24 : FixedArray[Int32] = FixedArray::make(ns16, 0)
  let bf : FixedArray[Double] = FixedArray::make(ns16, 0.0)
  assert_eq(dec16.decode_s16(seed_frame, b16), Ok)
  assert_eq(dec24.decode_s24(seed_frame, b24), Ok)
  assert_eq(decf.decode_f64(seed_frame, bf), Ok)
  assert_true(
    (Ok(dec16.decode_plc_s16(b16, offset=-1)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(dec24.decode_plc_s24(b24, stride=0)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  assert_true(
    (Ok(decf.decode_plc_f64(FixedArray::make(ns16 - 1, 0.0))) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  assert_eq(dec16.decode_plc_s16(b16), PlcConcealed)
  assert_eq(dec24.decode_plc_s24(b24), PlcConcealed)
  assert_eq(decf.decode_plc_f64(bf), PlcConcealed)
  for i = 0; i < ns16; i = i + 1 {
    assert_true(((b24[i] >> 8) - b16[i]).abs() <= 1)
    assert_true(((bf[i] * 32768.0).round().to_int() - b16[i]).abs() <= 1)
  }

  // 4. MultiChannelEncoder / MultiChannelDecoder S16, S24, Float64, and PLC block parity
  let menc16 = @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(
    Dt5m,
    Sr16k,
    2,
  )
  let menc24 = @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(
    Dt5m,
    Sr16k,
    2,
  )
  let mencf = @moon_bluetooth_lc3_codec.MultiChannelEncoder::new(Dt5m, Sr16k, 2)
  let mdec16 = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(
    Dt5m,
    Sr16k,
    2,
  )
  let mdec24 = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(
    Dt5m,
    Sr16k,
    2,
  )
  let mdecf = @moon_bluetooth_lc3_codec.MultiChannelDecoder::new(Dt5m, Sr16k, 2)
  assert_eq(menc16.sample_rate(), Sr16k)
  assert_eq(menc16.pcm_sample_rate(), Sr16k)
  assert_eq(menc16.frame_duration(), Dt5m)
  assert_eq(mdec16.sample_rate(), Sr16k)
  assert_eq(mdec16.pcm_sample_rate(), Sr16k)
  assert_eq(mdec16.frame_duration(), Dt5m)
  let mns = menc16.frame_samples()
  let in16 : FixedArray[Int32] = FixedArray::make(mns * 2, 0)
  let in24 : FixedArray[Int32] = FixedArray::make(mns * 2, 0)
  let inf : FixedArray[Double] = FixedArray::make(mns * 2, 0.0)
  for i = 0; i < mns * 2; i = i + 1 {
    let s = i * 131 % 16000 - 8000
    in16[i] = s
    in24[i] = s << 8
    inf[i] = s.to_double() / 32768.0
  }
  let blk16 = menc16.encode_block_s16(in16, 60)
  let blk24 = menc24.encode_block_s24(in24, 60)
  let blkf = mencf.encode_block_f64(inf, 60)
  assert_eq(blk16, blk24)
  assert_eq(blk16, blkf)
  let mo16 : FixedArray[Int32] = FixedArray::make(mns * 2, 0)
  let mo24 : FixedArray[Int32] = FixedArray::make(mns * 2, 0)
  let mof : FixedArray[Double] = FixedArray::make(mns * 2, 0.0)
  assert_eq(mdec16.decode_block_s16(blk16, mo16), 0)
  assert_eq(mdec24.decode_block_s24(blk24, mo24), 0)
  assert_eq(mdecf.decode_block_f64(blkf, mof), 0)
  assert_eq(mdec16.decode_plc_block_s16(mo16), 2)
  assert_eq(mdec24.decode_plc_block_s24(mo24), 2)
  assert_eq(mdecf.decode_plc_block_f64(mof), 2)
  for i = 0; i < mns * 2; i = i + 1 {
    assert_true(((mo24[i] >> 8) - mo16[i]).abs() <= 1)
    assert_true(((mof[i] * 32768.0).round().to_int() - mo16[i]).abs() <= 1)
  }
}
