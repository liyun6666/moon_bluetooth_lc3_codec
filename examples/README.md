# Sample Audio Inputs (`examples/`)

Ready-to-run audio fixtures for testing the `cmd/main` CLI and `docs/lc3.mjs` SDK immediately after cloning:

- `tone_44k1_24bit.wav` (`6,659` bytes): 50 ms `44.1 kHz` 24-bit signed PCM (`S24_3LE`) harmonic test tone (`220 Hz` + harmonics), exercising automatic Blackman-Harris windowed-sinc resampling (`44.1 kHz <-> 48 kHz`) and 24-bit WAV I/O.
- `speech_16k_32kbps.lc3` (`480` bytes): 100 ms `16 kHz` / `10 ms` / `32 kbps` voiced harmonic `.lc3` (`0xCC1C`) container stream, exercising zero-synthesis frame dissection (`info`), decoding, and simulated burst packet-loss PLC (`decode --drop`).

## Quick CLI Commands

```bash
moon run cmd/main -- info   examples/speech_16k_32kbps.lc3
moon run cmd/main -- verify examples/tone_44k1_24bit.wav -b 64000 -m 10
moon run cmd/main -- encode examples/tone_44k1_24bit.wav out.lc3 -b 64000 -m 10
moon run cmd/main -- decode examples/speech_16k_32kbps.lc3 out_plc.wav -b 24 --drop 3:2
```
