# `cmd/main` — Production LC3 CLI Encoder, Decoder, Bitstream Dissector & Verifier

Command-line toolkit for `liyun6666/moon_bluetooth_lc3_codec` supporting real filesystem `.wav` and `.lc3` (`0xCC1C`) I/O across `16`-bit PCM, `24`-bit PCM, `32/64`-bit IEEE float, and **any positive sample rate** (including `44.1 kHz`, `22.05 kHz`, `96 kHz` via automatic Blackman-Harris windowed-sinc resampling).

## Commands

```bash
# Encode any .wav file (16/24/32f/64f, 44.1 kHz / 48 kHz / 16 kHz / etc.) to standard .lc3
moon run cmd/main -- encode input.wav output.lc3 -b 64000 -m 10

# Decode any .lc3 file (including google/liblc3 elc3 files) to 16-bit, 24-bit, or 32f .wav
moon run cmd/main -- decode output.lc3 decoded_24.wav -b 24 -r 44100 --drop 10:3

# Inspect .lc3 container header, per-frame bandwidth histogram, quantizer gain, and voiced LTPF F0 Hz
moon run cmd/main -- info output.lc3

# Measure end-to-end compression ratio, SNR (dB), and RMS/Max error on a .wav file
moon run cmd/main -- verify input.wav -b 64000 -m 10

# Run built-in self-verification suite (default when invoked without arguments)
moon run cmd/main
```

`PLC concealed` counts channel-frames recovered by the decoder, including
corrupt frames and any losses requested with `--drop`. One lost stereo block
counts as two. The library method `Lc3File::decode_to_wav_rate_with_plc`
returns the same count alongside the WAV bytes for ordinary decoding.

Build a standalone native binary:

```bash
moon build cmd/main --target native --release
# Binary: _build/native/release/build/cmd/main/main.exe
```
