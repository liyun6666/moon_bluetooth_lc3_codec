# `cmd/main` — End-to-End LC3 Codec CLI Demo

Runnable command-line demonstration for `liyun6666/moon_bluetooth_lc3_codec`:

1. Decodes an embedded real `google/liblc3` (`elc3`) 16 kHz / 10 ms / 32 kbps `.lc3` stream.
2. Runs a pure-MoonBit `WAV -> .lc3 -> WAV` transcode roundtrip (`Lc3File::from_wav` / `Lc3File::decode_to_wav`) and prints compression ratio and SNR.
3. Simulates two consecutive dropped packets to demonstrate `Decoder::decode_plc_s16` concealment and recovery.
4. Demonstrates 2-channel stereo 48 kHz / 5 ms (LC3plus non-HR) `MultiChannelEncoder` / `MultiChannelDecoder` block encoding, decoding, and `decode_plc_block_s16` packet loss concealment.

```bash
moon run cmd/main
```
