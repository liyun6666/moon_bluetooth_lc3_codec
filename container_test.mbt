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
