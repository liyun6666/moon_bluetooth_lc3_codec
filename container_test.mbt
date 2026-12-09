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
