# moon_bluetooth_lc3_codec

Pure-MoonBit implementation of the **Bluetooth LE Audio Low Complexity Communication Codec (LC3)**, conforming to **Bluetooth SIG LC3 Specification v1.0** and **ETSI TS 103 634** (non-HR profile), with zero C/FFI runtime dependencies across `wasm-gc`, `wasm`, `js`, and `native` targets.

## Features (`0.3.4`)

- **PLC reporting**. `Lc3File::decode_to_wav_rate_with_plc` returns WAV bytes and the concealed channel-frame count in one pass. The CLI reports this count even without simulated loss.

- **Complete LC3 Encoder Pipeline**:
  - Dual-end bitstream writer & 24-bit arithmetic range encoder with carry propagation and `ac_terminate` (`bits_enc.mbt`)
  - Time-domain transient attack detector (`attdet.mbt`)
  - Forward MDCT with analysis windowing and input downsampling scaling (`mdct.mbt`)
  - 64-band energy estimation, near-Nyquist detection, and two-stage effective bandwidth detector (`energy.mbt`, `bwdet.mbt`)
  - SNS scale factor computation, attack smoothing, 32x8 LF/HF codebook search, forward DCT-16, 4-candidate MPVQ pulse search, enumeration, and 38-bit packing (`sns.mbt`)
  - TNS sub-divided normalized autocorrelation, Levinson-Durbin LPC recursion, low-bitrate weighting, reflection coefficient quantization, and forward lattice filtering (`tns.mbt`)
  - LTPF 50 Hz high-pass biquad, 12.8/6.4 kHz resampling, pitch correlation search, fractional-delay pitch refinement, and activation hysteresis (`ltpf.mbt`)
  - Spectral global gain rate-control loop (`estimate_gain`, `compute_nbits`, `adjust_gain`), residual/LSB encoding, and comfort noise estimation (`spec.mbt`)
  - Single-channel `Encoder` and 1-8 channel `MultiChannelEncoder` (S16/S24/Float64, `disable_ltpf`, `sr_pcm >= sr` downsampling; `encoder.mbt`)
- **Complete LC3 Decoder Pipeline**:
  - Dual-end bitstream reader & 24-bit arithmetic range decoder (`bits.mbt`)
  - Context-adaptive spectral decoding, residual & LSB refinement, and comfort noise filling (`spec.mbt`)
  - TNS all-pole lattice synthesis (`tns.mbt`), SNS MPVQ de-enumeration & inverse DCT-16 shaping (`sns.mbt`)
  - Mixed-radix FFT (`5 * 3^n3 * 2^n2`) & IMDCT overlap-add with upsampling (`mdct.mbt`)
  - LTPF fractional-delay postfilter (`ltpf.mbt`) and PLC packet loss concealment (`plc.mbt`)
  - Single-channel `Decoder` and 1-8 channel `MultiChannelDecoder` (S16/S24/Float64, slice decoding, single-frame & block-level PLC; `decoder.mbt`)
- **Production Streaming, Arbitrary-Rate Resampling, Bitstream Dissection & CLI / JS SDK**:
  - `StreamEncoder` & `StreamDecoder` (`stream.mbt`) for arbitrary PCM chunk sizes (e.g. 128-sample WebAudio blocks) with live ABR (`set_bitrate`) and automatic delay trimming
  - 512-phase Blackman-Harris windowed-sinc resampler (`resample.mbt`, `Lc3File::from_wav_auto`, `Lc3File::decode_to_wav_rate`) supporting `44.1 kHz`, `22.05 kHz`, `96 kHz` WAVs (`> 75 dB` SNR)
  - Zero-synthesis frame side-info dissector (`probe_frame`, `inspect.mbt`) extracting bandwidth, quantizer gain, TNS orders, SNS codebooks, and voiced LTPF `F0` Hz
  - Standard `.lc3` (`0xCC1C`) & 16/24/32f/64f WAV containers (`lc3bin.mbt`, `wav.mbt`), real file-I/O CLI (`cmd/main`: `encode`, `decode`, `info`, `verify`), Node/Browser ES Module SDK (`docs/lc3.mjs`), benchmark (`cmd/bench`), and live Wasm-GC workbench (`docs/index.html`)
- **Supported Parameters**: 8/16/24/32/48 kHz (upsampling on decode, downsampling on encode), 7.5/10 ms (LC3) + 2.5/5 ms (LC3plus non-HR), 1-8 interleaved channels, 20-400 bytes/frame.

## Installation

```bash
moon add liyun6666/moon_bluetooth_lc3_codec
```

## Quick Start

```mbt check
///|
test "encode, decode, and conceal LC3 frame" {
  let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let ns = enc.frame_samples()
  let pcm = FixedArray::make(ns, 0)
  let frame = enc.encode_s16(pcm, 40)
  assert_eq(frame.length(), 40)
  let out = FixedArray::make(ns, 0)
  assert_eq(dec.decode_s16(frame, out), Ok)
  assert_eq(dec.decode_plc_s16(out), PlcConcealed)
}
```

Encode a WAV buffer into a standard `.lc3` binary container and decode back to WAV:

```moonbit nocheck
///|
fn transcode_wav_roundtrip(
  wav_in : Bytes,
) -> Bytes raise @moon_bluetooth_lc3_codec.Lc3Error {
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav(wav_in, Dt10m, 32000)
  let parsed = @moon_bluetooth_lc3_codec.Lc3File::parse(lc3.to_bytes())
  parsed.decode_to_wav()
}
```

## Verification & Runnable Commands

```bash
moon run cmd/main -- info   examples/speech_16k_32kbps.lc3
moon run cmd/main -- verify examples/tone_44k1_24bit.wav -b 64000 -m 10
moon run cmd/main -- encode examples/tone_44k1_24bit.wav out.lc3 -b 64000 -m 10
moon run cmd/main -- decode examples/speech_16k_32kbps.lc3 out_24b.wav -b 24 --drop 3:2
moon run cmd/bench --release                         # 6 profiles, enc/dec ms, RTF and checksum
moon build cmd/wasm_demo --target wasm-gc --release  # 322 KB Wasm-GC, 0 host imports
moon check --deny-warn --target all
moon info
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon test --target all --release --deny-warn
```

### Verification against `google/liblc3`

The CI workflow runs all four MoonBit targets in debug and release mode on Linux, macOS and Windows. Linux also builds the reference tools and checks 21 freshly generated profiles in both directions. To reproduce that step from a Git checkout, run `moon run tools/reference.mbtx` with Git, GCC, Node.js and the native MoonBit toolchain installed. See [BENCHMARK.md](BENCHMARK.md) for the pinned upstream revision, generated signals and acceptance thresholds.

The regular `moon test` suite uses stored reference vectors. The following results describe those fixtures and the offline liblc3 comparisons performed for v0.3.3.

- **Decoder differential suites (`differential_test.mbt`, `differential_lc3plus_test.mbt`)**: 20 streams (`11` standard `7.5/10 ms` + `9` LC3plus non-HR `2.5/5 ms`) encoded by `elc3` and decoded by `dlc3` / `lc3_decode` PLC oracle (8-48 kHz, high-rate LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 20 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **Encoder interoperability suites (`interop_test.mbt`, `interop_lc3plus_test.mbt`)**: 29 scenarios (`13` standard `7.5/10 ms` + `16` LC3plus non-HR `2.5/5 ms`) cross-validated against `elc3`/`dlc3` (0 decode errors, 22/29 byte-for-byte identical; 4 `2.5/5 ms` `f0` diffs avoid an upstream `liblc3` `rm / sqrt(e0 * 0.0) = +inf` quirk).
- **Production streaming, resampling, containers & fuzzing (`production_test.mbt`, `container_test.mbt`, `edge_cases_test.mbt`)**: `44.1 kHz <-> 48 kHz` sinc resampler (`> 75 dB` SNR, `> 60 dB` anti-alias), 128-sample `StreamEncoder`/`StreamDecoder` bit-exactness & live ABR, `probe_frame` pitch/bandwidth telemetry, 16/24/32f/64f WAV parsing + 24-bit `elc3`/`dlc3 -b 24` parity, `offset`/`stride`/overflow/EOF guards, `mbt check` API doctests, and 640-frame strided sentinel fuzzing. WAV export regressions also check per-channel PLC counts before and after resampling.

### Performance Summary (`0.3.3`, Node v22.20.0, i7-13650HX)

See [BENCHMARK.md](BENCHMARK.md) for full methodology, `> 100x` caching speedups, zero-allocation DSP optimizations, and same-session C `google/liblc3` comparison:

- **`wasm-gc` (`321,722` bytes, `0` host imports, 2000f steady-state)**: encode **`170.4x–686.8x RT`** (`RTF 0.0015–0.0059`), decode **`479.2x–1832.2x RT`** (`RTF 0.0005–0.0021`), within **`1.67x–3.25x`** of scalar `gcc -O2` C `liblc3` across 16–48 kHz profiles.
- **`js` (`679,164` bytes, 2000f steady-state)**: encode **`28.7x–175.8x RT`**, decode **`75.4x–601.2x RT`** (`24.5x` cumulative JS encode speedup over `0.2.0` on `sr16k_10m_32k_mono`).
- **Multi-frame & streaming bottlenecks (`0.3.2`)**: `Lc3Codec.inspectLc3` on 1,001 channel-frames accelerated **`282.2x`** (`372.49 ms -> 1.32 ms`); 128-sample WebAudio chunked `44.1 -> 48 kHz` sinc resampling accelerated **`173.7x`** (`1077.37 ms -> 6.20 ms` on `wasm-gc`).

## Browser Wasm-GC Audio & Bitstream Workbench

- **Live Demo (GitHub Pages)**: <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>
- **Capabilities**: LE Audio / Auracast / LC3plus presets, voiced formant & musical arpeggio synthesis, live microphone recording, 3-way A/B/C listening (Original vs LC3+PLC vs Zero-Fill Drop), HiDPI PLC-zoomed waveform & 1024-pt FFT spectrum analyzer, `.lc3` per-frame hex inspector, 16/24/32f `.wav` export, and live in-browser Wasm-GC RTF benchmark.
- **Local Preview**: Open `docs/index.html` over HTTP (e.g. `python -m http.server 8765 --directory docs`) in a WebAssembly GC-capable browser (Chrome 119+ / Edge 119+ / Firefox 120+ / Safari 18.2+).

## Scope Boundaries & Release Notes

- **Non-goals**: No BLE HCI/ISO wireless stack, no runtime C/FFI dependencies (`liblc3` is offline reference/benchmark only), and no LC3plus HR high-resolution mode (96 kHz / 48 kHz HR).
- **CI & Package History Notes**: Tag `v0.2.0` CI run `51075444073` failed on `moon 0.1.20261207` (`Error: [0027]` in `cmd/wasm_demo/moon.pkg`); fixed in `v0.2.1` and superseded by `v0.3.3`. Historical Mooncakes entries `liyun6666/moon_lc3@0.1.0` and `liyun6666/bluetooth_lc3_codec@0.1.0` are pre-rename snapshots of this single repository and have been marked deprecated.

## References & Attribution

This library implements the Bluetooth SIG LC3 v1.0 / ETSI TS 103 634 standard. Algorithmic structure, normative lookup tables, and bidirectional reference tests are ported/adapted from and cross-checked against:

- **google/liblc3** - <https://github.com/google/liblc3> (Copyright 2022 Google LLC, Apache-2.0)

## License

Licensed under the [Apache License, Version 2.0](LICENSE) (verbatim official text). See [NOTICE](NOTICE) and per-file headers for attribution details.
