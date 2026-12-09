///|
test "Decoder rejects invalid upsampling and invalid frame byte sizes" {
  let bad_up = Ok(
    @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr48k, sr_pcm=Sr16k),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_up is Err(_))
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  assert_eq(dec.frame_samples(), 160)
  assert_eq(dec.delay_samples(), 40)
  let pcm : FixedArray[Int32] = FixedArray::make(160, 0)
  let too_short = Ok(dec.decode_s16(Bytes::make(10, b'\x00'), pcm)) catch {
    e => Err(e)
  }
  assert_true(too_short is Err(_))
}

///|
test "Decoder invokes PLC cleanly on missing or corrupted frames" {
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let pcm : FixedArray[Int32] = FixedArray::make(160, 0)
  let st_plc = dec.decode_plc_s16(pcm)
  assert_eq(st_plc, PlcConcealed)
  // All-0xFF triggers invalid SNS mux_code and falls back to PLC cleanly
  let st_bad = dec.decode_s16(Bytes::make(40, b'\xFF'), pcm)
  assert_eq(st_bad, PlcConcealed)
}
