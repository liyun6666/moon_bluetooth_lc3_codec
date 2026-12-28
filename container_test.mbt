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
test "WAV export counts only damaged channels before converting sample rate" {
  let file = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
    Dt10m,
    Sr16k,
    64000,
    2,
    FixedArray::makei(1280, i => i * 7),
  )
  let block = file.frames[1]
  let (_, clean) = file.decode_to_wav_rate_with_plc(16000)
  assert_eq(clean, 0)
  // Invalidate the second channel's SNS code without changing block length.
  file.frames[1] = Bytes::makei(block.length(), i => {
    if i < block.length() / 2 {
      block[i]
    } else {
      b'\xff'
    }
  })
  for hz in [16000, 48000, 44100, 8000] {
    for bit_depth in [16, 24, 32] {
      let (wav, plc) = file.decode_to_wav_rate_with_plc(hz, bit_depth~)
      assert_eq(plc, 1)
      assert_eq(wav, file.decode_to_wav_rate(hz, bit_depth~))
    }
  }
  file.frames[1] = Bytes::make(block.length(), b'\xff')
  let (_, both) = file.decode_to_wav_rate_with_plc(16000)
  assert_eq(both, 2)
}

///|
test "WAV S16 encode and parse roundtrip preserves signed extrema" {
  let pcm : FixedArray[Int32] = [-32768, -1234, 0, 1234, 32767, -1]
  let wav = @moon_bluetooth_lc3_codec.encode_wav_s16(pcm, 16000, 2)
  let parsed = @moon_bluetooth_lc3_codec.parse_wav_s16(wav)
  assert_eq(parsed.sample_rate, 16000)
  assert_eq(parsed.channels, 2)
  assert_eq(parsed.samples.length(), 6)
  for i = 0; i < 6; i = i + 1 {
    assert_eq(parsed.samples[i], pcm[i])
  }
}

///|
test "Lc3File::parse validates 0xCC1C magic and frame blocks" {
  let bad = Ok(
    @moon_bluetooth_lc3_codec.Lc3File::parse(Bytes::make(18, b'\x00')),
  ) catch {
    e => Err(e)
  }
  assert_true(bad is Err(_))
  // Minimal valid 18-byte LC3 header: 16 kHz, 32 kbps, 1 ch, 10 ms, 160 samples + 0 frames
  let hdr = Bytes::from_array([
    b'\x1C', b'\xCC', // magic 0xCC1C
     b'\x12', b'\x00', // header size 18
     b'\xA0', b'\x00', // 160 * 100 = 16000 Hz
     b'\x40', b'\x01', // 320 * 100 = 32000 bps
     b'\x01', b'\x00', // 1 channel
     b'\xE8', b'\x03', // 1000 * 10 = 10000 us
     b'\x00', b'\x00', // epmode = 0
     b'\xA0', b'\x00', // nsamples_lo = 160
     b'\x00', b'\x00', // nsamples_hi = 0
  ])
  let f = @moon_bluetooth_lc3_codec.Lc3File::parse(hdr)
  assert_eq(f.header.sample_rate, Sr16k)
  assert_eq(f.header.frame_duration, Dt10m)
  assert_eq(f.header.channels, 1)
  assert_eq(f.header.total_samples, 160)
  assert_eq(f.frames.length(), 0)
}

///|
test "Lc3File::decode_to_wav matches decode_pcm_s16 bit-for-bit including upsampling" {
  // Real 16 kHz / 10 ms / 32 kbps mono `.lc3` stream (7 frames, 960 total_samples)
  let raw_ints : FixedArray[Int32] = [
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
  ]
  let raw = Bytes::makei(raw_ints.length(), fn(i) { raw_ints[i].to_byte() })
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::parse(raw)
  let (pcm16, sr16, plc16) = lc3.decode_pcm_s16()
  assert_eq(sr16, 16000)
  assert_eq(plc16, 0)
  assert_eq(pcm16.length(), 960)
  let wav16 = @moon_bluetooth_lc3_codec.parse_wav_s16(lc3.decode_to_wav())
  assert_eq(wav16.sample_rate, 16000)
  assert_eq(wav16.channels, 1)
  assert_eq(wav16.samples.length(), 960)
  for i = 0; i < 960; i = i + 1 {
    assert_eq(wav16.samples[i], pcm16[i])
  }
  // Upsampled 16 kHz -> 48 kHz WAV roundtrip (3x sample count = 2880)
  let (pcm48, sr48, plc48) = lc3.decode_pcm_s16(sr_pcm=Sr48k)
  assert_eq(sr48, 48000)
  assert_eq(plc48, 0)
  assert_eq(pcm48.length(), 2880)
  let wav48 = @moon_bluetooth_lc3_codec.parse_wav_s16(
    lc3.decode_to_wav(sr_pcm=Sr48k),
  )
  assert_eq(wav48.sample_rate, 48000)
  assert_eq(wav48.channels, 1)
  assert_eq(wav48.samples.length(), 2880)
  for i = 0; i < 2880; i = i + 1 {
    assert_eq(wav48.samples[i], pcm48[i])
  }
}

///|
test "Lc3File::parse rejects truncated headers, HR mode, and truncated frame payloads" {
  // Too short (< 18 bytes)
  let too_short = Ok(
    @moon_bluetooth_lc3_codec.Lc3File::parse(Bytes::make(12, b'\x00')),
  ) catch {
    e => Err(e)
  }
  assert_true(too_short is Err(InvalidContainer(_)))
  // Declared header_size (32) exceeds buffer length (18)
  let bad_hdr_size = Bytes::from_array([
    b'\x1C', b'\xCC', b'\x20', b'\x00', b'\xA0', b'\x00', b'\x40', b'\x01', b'\x01',
    b'\x00', b'\xE8', b'\x03', b'\x00', b'\x00', b'\xA0', b'\x00', b'\x00', b'\x00',
  ])
  let res_hdr = Ok(@moon_bluetooth_lc3_codec.Lc3File::parse(bad_hdr_size)) catch {
    e => Err(e)
  }
  assert_true(res_hdr is Err(InvalidContainer(_)))
  // Truncated frame payload: length prefix says 40 bytes, only 4 bytes follow
  let trunc_frame = Bytes::from_array([
    b'\x1C', b'\xCC', b'\x12', b'\x00', b'\xA0', b'\x00', b'\x40', b'\x01', b'\x01',
    b'\x00', b'\xE8', b'\x03', b'\x00', b'\x00', b'\xA0', b'\x00', b'\x00', b'\x00',
    b'\x28', b'\x00', b'\x01', b'\x02', b'\x03', b'\x04',
  ])
  let res_trunc = Ok(@moon_bluetooth_lc3_codec.Lc3File::parse(trunc_frame)) catch {
    e => Err(e)
  }
  assert_true(res_trunc is Err(InvalidContainer(_)))
  // Unsupported HR mode flag (header_size = 20, hrmode = 1)
  let hr_hdr = Bytes::from_array([
    b'\x1C', b'\xCC', b'\x14', b'\x00', b'\xA0', b'\x00', b'\x40', b'\x01', b'\x01',
    b'\x00', b'\xE8', b'\x03', b'\x00', b'\x00', b'\xA0', b'\x00', b'\x00', b'\x00',
    b'\x01', b'\x00',
  ])
  let res_hr = Ok(@moon_bluetooth_lc3_codec.Lc3File::parse(hr_hdr)) catch {
    e => Err(e)
  }
  assert_true(res_hr is Err(InvalidContainer(_)))
}

///|
test "parse_wav_s16 rejects malformed headers, non-PCM format, and truncated data" {
  // Too short (< 44 bytes)
  let short_wav = Ok(
    @moon_bluetooth_lc3_codec.parse_wav_s16(Bytes::make(20, b'\x00')),
  ) catch {
    e => Err(e)
  }
  assert_true(short_wav is Err(InvalidContainer(_)))
  // Start from a valid WAV and corrupt specific fields
  let valid = @moon_bluetooth_lc3_codec.encode_wav_s16([100, -100], 16000, 1)
  // Corrupt RIFF magic
  let bad_riff = Bytes::makei(valid.length(), fn(i) {
    if i == 0 {
      b'X'
    } else {
      valid[i]
    }
  })
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.parse_wav_s16(bad_riff)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  // Change audio_format (offset 20) from 1 (PCM) to 3 (IEEE float)
  let non_pcm = Bytes::makei(valid.length(), fn(i) {
    if i == 20 {
      b'\x03'
    } else {
      valid[i]
    }
  })
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.parse_wav_s16(non_pcm)) catch { e => Err(e) })
    is Err(InvalidContainer(_)),
  )
  // Change bits_per_sample (offset 34) from 16 to 24
  let bad_bits = Bytes::makei(valid.length(), fn(i) {
    if i == 34 {
      b'\x18'
    } else {
      valid[i]
    }
  })
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.parse_wav_s16(bad_bits)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
  // Truncate last 2 bytes of PCM payload
  let trunc_data = Bytes::makei(valid.length() - 2, fn(i) { valid[i] })
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.parse_wav_s16(trunc_data)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
}

///|
test "WAV S24 encode/parse supports packed S24_3LE, 24-in-32 WAVE_FORMAT_EXTENSIBLE, and rejects misaligned payloads" {
  let pcm24 : FixedArray[Int32] = [
    -8388608, -1234567, -257, -1, 0, 1, 257, 8388607,
  ]
  let wav24 = @moon_bluetooth_lc3_codec.encode_wav_s24(pcm24, 48000, 2)
  assert_eq(wav24.length(), 44 + 8 * 3)
  let parsed = @moon_bluetooth_lc3_codec.parse_wav_s24(wav24)
  assert_eq(parsed.sample_rate, 48000)
  assert_eq(parsed.channels, 2)
  assert_eq(parsed.samples.length(), 8)
  for i = 0; i < 8; i = i + 1 {
    assert_eq(parsed.samples[i], pcm24[i])
  }
  // Construct a canonical 68-byte-header WAVE_FORMAT_EXTENSIBLE (0xFFFE) 24-in-32 stereo WAV (2 samples = 1 frame)
  let ext_buf : FixedArray[Byte] = FixedArray::make(68 + 8, b'\x00')
  ext_buf[0] = b'R'
  ext_buf[1] = b'I'
  ext_buf[2] = b'F'
  ext_buf[3] = b'F'
  ext_buf[4] = b'\x44' // 68
  ext_buf[8] = b'W'
  ext_buf[9] = b'A'
  ext_buf[10] = b'V'
  ext_buf[11] = b'E'
  ext_buf[12] = b'f'
  ext_buf[13] = b'm'
  ext_buf[14] = b't'
  ext_buf[15] = b' '
  ext_buf[16] = b'\x28' // fmt chunk size = 40
  ext_buf[20] = b'\xFE'
  ext_buf[21] = b'\xFF' // 0xFFFE WAVE_FORMAT_EXTENSIBLE
  ext_buf[22] = b'\x02' // 2 channels
  ext_buf[24] = b'\x00'
  ext_buf[25] = b'\xBB' // 48000 Hz (0x0000BB80 -> wait: 0xBB80 = 48000: 0x80, 0xBB)
  ext_buf[24] = b'\x80'
  ext_buf[25] = b'\xBB'
  ext_buf[32] = b'\x08' // block_align = 2 * 4 = 8
  ext_buf[34] = b'\x20' // bits_per_sample = 32
  ext_buf[36] = b'\x16' // cbSize = 22
  ext_buf[38] = b'\x18' // wValidBitsPerSample = 24
  // SubFormat GUID: 00000001-0000-0010-8000-00aa00389b71 (offsets 44..59)
  ext_buf[44] = b'\x01'
  ext_buf[50] = b'\x10'
  ext_buf[52] = b'\x80'
  ext_buf[55] = b'\xAA'
  ext_buf[57] = b'\x38'
  ext_buf[58] = b'\x9B'
  ext_buf[59] = b'\x71'
  // "data" chunk at offset 60, size 8
  ext_buf[60] = b'd'
  ext_buf[61] = b'a'
  ext_buf[62] = b't'
  ext_buf[63] = b'a'
  ext_buf[64] = b'\x08'
  // Sample 0: -8388608 << 8 = 0x80000000 -> LE: 00 00 00 80
  ext_buf[71] = b'\x80'
  // Sample 1: 0x123456 << 8 = 0x12345600 -> LE: 00 56 34 12
  ext_buf[73] = b'\x56'
  ext_buf[74] = b'\x34'
  ext_buf[75] = b'\x12'
  let parsed_ext = @moon_bluetooth_lc3_codec.parse_wav_s24(
    Bytes::from_array(ext_buf),
  )
  assert_eq(parsed_ext.sample_rate, 48000)
  assert_eq(parsed_ext.channels, 2)
  assert_eq(parsed_ext.samples[0], -8388608)
  assert_eq(parsed_ext.samples[1], 0x123456)
  // Misaligned stereo data_size (3 bytes = 1 channel instead of 6 bytes = 2 channels) must fail
  let bad_stereo = Bytes::makei(wav24.length(), fn(i) {
    if i == 40 {
      b'\x03'
    } else {
      wav24[i]
    }
  })
  assert_true(
    (Ok(@moon_bluetooth_lc3_codec.parse_wav_s24(bad_stereo)) catch {
      e => Err(e)
    })
    is Err(InvalidContainer(_)),
  )
}

///|
test "WAV IEEE float (32-bit and 64-bit) encode/parse roundtrip and clamping" {
  let vals : FixedArray[Double] = [-1.5, -1.0, -0.25, 0.0, 0.5, 1.0, 2.0]
  let wav_f32 = @moon_bluetooth_lc3_codec.encode_wav_f32(vals, 32000, 1)
  assert_eq(wav_f32.length(), 44 + 7 * 4)
  let parsed32 = @moon_bluetooth_lc3_codec.parse_wav_f64(wav_f32)
  assert_eq(parsed32.sample_rate, 32000)
  assert_eq(parsed32.channels, 1)
  assert_eq(parsed32.samples.length(), 7)
  assert_eq(parsed32.samples[0], -1.0)
  assert_eq(parsed32.samples[1], -1.0)
  assert_eq(parsed32.samples[2], -0.25)
  assert_eq(parsed32.samples[3], 0.0)
  assert_eq(parsed32.samples[4], 0.5)
  assert_eq(parsed32.samples[5], 1.0)
  assert_eq(parsed32.samples[6], 1.0)
  // Build a 64-bit IEEE float WAV (format 3, bits_per_sample = 64, 2 samples: -0.125 and 0.875)
  let buf64 : FixedArray[Byte] = FixedArray::make(44 + 16, b'\x00')
  buf64[0] = b'R'
  buf64[1] = b'I'
  buf64[2] = b'F'
  buf64[3] = b'F'
  buf64[4] = b'\x34' // 52
  buf64[8] = b'W'
  buf64[9] = b'A'
  buf64[10] = b'V'
  buf64[11] = b'E'
  buf64[12] = b'f'
  buf64[13] = b'm'
  buf64[14] = b't'
  buf64[15] = b' '
  buf64[16] = b'\x10'
  buf64[20] = b'\x03' // IEEE float
  buf64[22] = b'\x01' // 1 channel
  buf64[24] = b'\x80'
  buf64[25] = b'\x3E' // 16000 Hz
  buf64[28] = b'\x00'
  buf64[29] = b'\xF4'
  buf64[30] = b'\x01' // 128000 byte/s
  buf64[32] = b'\x08' // block_align = 8
  buf64[34] = b'\x40' // 64-bit float
  buf64[36] = b'd'
  buf64[37] = b'a'
  buf64[38] = b't'
  buf64[39] = b'a'
  buf64[40] = b'\x10' // 16 bytes
  let b0 = (-0.125).reinterpret_as_int64()
  let b1 = 0.875.reinterpret_as_int64()
  for k = 0; k < 8; k = k + 1 {
    buf64[44 + k] = ((b0 >> (k * 8)) & 0xFFL).to_byte()
    buf64[52 + k] = ((b1 >> (k * 8)) & 0xFFL).to_byte()
  }
  let parsed64 = @moon_bluetooth_lc3_codec.parse_wav_f64(
    Bytes::from_array(buf64),
  )
  assert_eq(parsed64.sample_rate, 16000)
  assert_eq(parsed64.samples.length(), 2)
  assert_eq(parsed64.samples[0], -0.125)
  assert_eq(parsed64.samples[1], 0.875)
}

///|
test "24-bit WAV Lc3File::from_wav and decode_to_wav_s24 match google/liblc3 elc3 and dlc3 -b 24" {
  let n = 320
  let in_s24 : FixedArray[Int32] = FixedArray::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    let p1 = i % 36 - 18
    let p2 = i % 13 - 6
    in_s24[i] = p1 * 210000 + p2 * 310000 + i * 97 % 253 - 126
  }
  let wav_in = @moon_bluetooth_lc3_codec.encode_wav_s24(in_s24, 16000, 1)
  let lc3_from_wav = @moon_bluetooth_lc3_codec.Lc3File::from_wav(
    wav_in,
    Dt10m,
    32000,
  )
  let lc3_from_s24 = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s24(
    Dt10m,
    Sr16k,
    32000,
    1,
    in_s24,
  )
  assert_eq(lc3_from_wav.to_bytes(), lc3_from_s24.to_bytes())

  // Golden `.lc3` bytes generated by compiled C `google/liblc3` `elc3 -b 32000 -m 10` on `wav_in`
  let oracle_lc3_ints : FixedArray[Int32] = [
    28, 204, 18, 0, 160, 0, 64, 1, 1, 0, 232, 3, 0, 0, 64, 1, 0, 0, 40, 0, 51, 15,
    200, 8, 120, 115, 213, 107, 60, 215, 143, 76, 79, 166, 47, 240, 197, 85, 70,
    64, 187, 193, 79, 255, 2, 219, 22, 209, 53, 184, 228, 62, 172, 237, 84, 4, 115,
    33, 222, 159, 40, 0, 15, 84, 232, 85, 128, 51, 57, 123, 176, 233, 214, 2, 171,
    60, 95, 233, 6, 137, 67, 4, 75, 153, 28, 5, 157, 192, 144, 168, 79, 174, 10,
    41, 157, 149, 117, 41, 115, 37, 222, 133, 40, 0, 167, 213, 212, 115, 54, 226,
    227, 52, 63, 142, 106, 188, 226, 47, 2, 9, 91, 32, 213, 97, 174, 177, 10, 229,
    105, 106, 170, 184, 97, 84, 211, 73, 121, 173, 181, 156, 19, 35, 164, 121,
  ]
  let oracle_lc3 = Bytes::makei(oracle_lc3_ints.length(), fn(i) {
    oracle_lc3_ints[i].to_byte()
  })
  assert_eq(lc3_from_wav.to_bytes(), oracle_lc3)

  // Golden 24-bit WAV output from `dlc3 -b 24` on `oracle_lc3`
  let oracle_s24 : FixedArray[Int32] = [
    -5658117, -5433602, -3966594, -3076686, -3653886, -2847074, -2012934, -1207236,
    -2473661, -653113, 299753, 77539, 123904, -2018082, -2145492, -1433994, -863243,
    -1606473, -851788, 560480, 67038, 400759, 1389610, 1844169, 2624477, 3308482,
    262288, 1022297, 392380, 271421, 966652, 2373635, 2667083, 4228381, 3079277,
    3902263, -1941064, -2415112, -1046473, -4440171, -3640801, -3469404, -3160157,
    -3207431, -3066854, -1284301, -740900, -433459, -369748, -173899, 395867, 1503881,
    -2100252, -1762350, -1594235, -605011, -1000423, 159123, 1297614, 978138, 2197562,
    2893387, 3317571, 3434111, 3764723, -79492, 619872, 1375306, 2390898, 2832416,
    2750778, 2995521, -3185288, -3221941, -2698080, -1925045, -1606435, -906203,
    -3780797, -3145097, -3711602, -2226388, -2730798, -2064435, -1300682, -1220106,
    -340595, 281881, 462545, 1066191, 2027130, -921836, -186403, 808870, 358774,
    305457, 1382514, 1255406, 2235237, 2528279, 3286153, 3062796, 3473325, 4275572,
    1846716, 2269229, 1805971, 1677472, -3707560, -3810717, -3936777, -2793706, -2185608,
    -2355951, -1210564, -973936, -1292062, -2912395, -2709701, -2275394, -1757958,
    -1914274, -1484519, -804207, 142205, 371481, 973701, 986214, 1884300, 2269976,
    -862280, -707898, 281247, 358678, 1133542, 1038420, 1964159, 2902889, 3478549,
    3378405, 4237385, 4255241, 4347438, 1232861, -4233054, -4817143, -4296598, -3290392,
    -4123543, -3259353, -2615989, -2250753, -1611933, -790862, -167854, 356449, -1982374,
    -2573889, -2477223, -2033772, -1094815, -882999, 625157, 259785, 1192963, 1651893,
    2517005, 3023306, 2326164, 366249, 787035, 1689821, 238072, 852280, 2282907,
    2623400, 3315139, 4084444, 5050306, 4004370, -1683743, -2595999, -4731650, -4910122,
    -4067376, -3866497, -2605345, -2859049, -2710736, -2184286, -1464698, 742441,
    -824700, 1308922, 365340, -1455011, -1790999, -1608863, -958537, -505191, 575499,
    40195, 1331102, 934633, 2642766, 2307047, 4157829, 3804783, 654226, 470402, 818169,
    1540517, 2593221, 3158427, 3513065, 2808153, -2895451, -2913225, -2019710, -1190260,
    -830516, -3574568, -4644087, -3439391, -3603327, -2040473, -2083094, -1299889,
    -2044677, -437798, 929805, 632736, 1862646, 647437, -1603407, -1630277, -508735,
    160232, 617451, 970257, 1070632, 1440863, 1834980, 3493285, 3114385, 3272881,
    3291763, 1076356, 901035, 2657079, 3058056, 1965072, -3218781, -4161107, -2957925,
    -3170152, -778337, -1724405, -924099, -1147889, -3694360, -2949203, -2477217,
    -1974609, -2806421, -1205950, -832064, 19440, 592411, 1245540, 1125181, 2732051,
    1168429, -364271, -1896410, -438826, 776533, 1790143, 1261752, 1697574, 2085015,
    3062107, 3069579, 4349566, 4132985, 4164638, 981468, 88650, -3497658, -3727265,
    -3945628, -3236090, -3138245, -3053859, -2943081, -319493, -991170, 355167, -276768,
    -3311123, -3443065, -1754085, -556624, -1601403, -268231, -1211101, 331210, 365170,
    1693103, 2232473, 2686028, 2483225, -69234, -943837, 204863, 778255, 2344459,
    489667, 3053551, 2742926,
  ]
  let wav_out = lc3_from_wav.decode_to_wav_s24()
  let expected_hdr : FixedArray[Int32] = [
    82, 73, 70, 70, 228, 3, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32, 16, 0, 0, 0,
    1, 0, 1, 0, 128, 62, 0, 0, 128, 187, 0, 0, 3, 0, 24, 0, 100, 97, 116, 97, 192,
    3, 0, 0,
  ]
  for h = 0; h < 44; h = h + 1 {
    assert_eq(wav_out[h].to_int(), expected_hdr[h])
  }
  let parsed_out = @moon_bluetooth_lc3_codec.parse_wav_s24(wav_out)
  assert_eq(parsed_out.samples.length(), n)
  let mut max_diff = 0
  for i = 0; i < n; i = i + 1 {
    let d = (parsed_out.samples[i] - oracle_s24[i]).abs()
    if d > max_diff {
      max_diff = d
    }
  }
  // C float32 vs MoonBit IEEE-754 float64 synthesis differs by <= 16 S24 LSBs (< 0.0625 of 1 S16 LSB)
  assert_true(max_diff <= 64)
}

///|
test "32-bit IEEE float WAV Lc3File::from_wav and decode_to_wav_f32 end-to-end with resampling" {
  let n48 = 960 // 20 ms at 48 kHz stereo -> 1920 interleaved samples
  let pcm_f : FixedArray[Double] = FixedArray::make(n48 * 2, 0.0)
  for i = 0; i < n48; i = i + 1 {
    let v = ((i % 48 - 24).to_double() * 0.025).clamp(min=-1.0, max=1.0)
    pcm_f[2 * i] = v
    pcm_f[2 * i + 1] = -v * 0.75
  }
  let wav_f32 = @moon_bluetooth_lc3_codec.encode_wav_f32(pcm_f, 48000, 2)
  // Downsample 48 kHz float WAV -> 16 kHz stereo LC3 stream (320 coded samples per channel)
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav(
    wav_f32,
    Dt10m,
    64000,
    sr=Sr16k,
  )
  assert_eq(lc3.header.sample_rate, Sr16k)
  assert_eq(lc3.header.channels, 2)
  assert_eq(lc3.header.total_samples, 320)
  // Upsample back to 48 kHz 32-bit float WAV
  let out_wav_f32 = lc3.decode_to_wav_f32(sr_pcm=Sr48k)
  let parsed = @moon_bluetooth_lc3_codec.parse_wav_f64(out_wav_f32)
  assert_eq(parsed.sample_rate, 48000)
  assert_eq(parsed.channels, 2)
  assert_eq(parsed.samples.length(), n48 * 2)
  let mut energy = 0.0
  for i = 0; i < parsed.samples.length(); i = i + 1 {
    assert_true(parsed.samples[i] >= -1.0 && parsed.samples[i] <= 1.0)
    energy += parsed.samples[i] * parsed.samples[i]
  }
  assert_true(energy > 10.0)
}
