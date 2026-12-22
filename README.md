# moon_bluetooth_lc3_codec

Pure-MoonBit implementation of the **Bluetooth LE Audio Low Complexity Communication Codec (LC3)**, conforming to **Bluetooth SIG LC3 Specification v1.0** and **ETSI TS 103 634** (non-HR profile), with zero C/FFI runtime dependencies across `wasm-gc`, `js`, and `native` targets.

## Features (`0.2.0`)

- **Complete LC3 Encoder Pipeline**:
  - Dual-end bitstream writer & 24-bit arithmetic range encoder with carry propagation and `ac_terminate` (`bits_enc.mbt`)
  - Time-domain transient attack detector (`attdet.mbt`)
  - Forward MDCT with analysis windowing and input downsampling scaling (`mdct.mbt`)
  - 64-band energy estimation, near-Nyquist detection, and two-stage effective bandwidth detector (`energy.mbt`, `bwdet.mbt`)
  - SNS scale factor computation, attack smoothing, 32x8 LF/HF codebook search, forward DCT-16, 4-candidate MPVQ pulse search, enumeration, and 38-bit packing (`sns.mbt`)
  - TNS sub-divided normalized autocorrelation, Levinson-Durbin LPC recursion, low-bitrate weighting, reflection coefficient quantization, and forward lattice filtering (`tns.mbt`)
  - LTPF 50 Hz high-pass biquad, 12.8/6.4 kHz resampling, pitch correlation search, fractional-delay pitch refinement, and activation hysteresis (`ltpf.mbt`)
  - Spectral global gain rate-control loop (`estimate_gain`, `compute_nbits`, `adjust_gain`), residual/LSB encoding, and comfort noise estimation (`spec.mbt`)
  - Single-channel `Encoder` (S16/S24/Float64, `disable_ltpf`, `sr_pcm >= sr` downsampling) and 1-8 channel `MultiChannelEncoder` (`encoder.mbt`)
- **Complete LC3 Decoder Pipeline**:
  - Dual-end bitstream reader & 24-bit arithmetic range decoder (`bits.mbt`)
  - Context-adaptive spectral decoding, residual & LSB refinement, and comfort noise filling (`spec.mbt`)
  - TNS all-pole lattice synthesis (`tns.mbt`), SNS MPVQ de-enumeration & inverse DCT-16 shaping (`sns.mbt`)
  - Mixed-radix FFT (`5 * 3^n3 * 2^n2`) & IMDCT overlap-add with upsampling (`mdct.mbt`)
  - LTPF fractional-delay postfilter (`ltpf.mbt`) and PLC packet loss concealment (`plc.mbt`)
  - Single-channel `Decoder` (S16/S24/Float64) and 1-8 channel `MultiChannelDecoder` (`decoder.mbt`)
- **Containers, CLI, Benchmarks & Browser Wasm-GC Playground**:
  - Standard `.lc3` (`0xCC1C`) container reader & writer with delay compensation (`lc3bin.mbt`)
  - Canonical 16-bit PCM RIFF/WAVE encoder & parser (`wav.mbt`)
  - End-to-end demo (`cmd/main`), multi-target benchmark (`cmd/bench`, [BENCHMARK.md](BENCHMARK.md)), and client-side Wasm-GC WebAudio playground (`cmd/wasm_demo`, [docs/index.html](docs/index.html))
- **Supported Parameters**: 8/16/24/32/48 kHz (upsampling on decode, downsampling on encode), 7.5/10 ms (LC3) + 2.5/5 ms (LC3plus non-HR), 1-8 interleaved channels, 20-400 bytes/frame.

## Installation

```bash
moon add liyun6666/moon_bluetooth_lc3_codec
```

## Quick Start

```moonbit
let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
let ns = enc.frame_samples()
let pcm : FixedArray[Int32] = FixedArray::make(ns, 0)
let frame = enc.encode_s16(pcm, 40)
let out : FixedArray[Int32] = FixedArray::make(ns, 0)
let status = dec.decode_s16(frame, out)
```

Encode PCM into a standard `.lc3` binary container and decode back to WAV:

```moonbit
let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
  Dt10m, Sr16k, 32000, 1, pcm,
)
let parsed = @moon_bluetooth_lc3_codec.Lc3File::parse(lc3.to_bytes())
let wav_bytes = parsed.decode_to_wav()
```

## Verification & Runnable Commands

```bash
moon run cmd/main                                    # End-to-end encode/decode/PLC demo
moon run cmd/bench --release                         # 6-profile multi-target benchmark
moon build cmd/wasm_demo --target wasm-gc --release  # 290 KB Wasm-GC, 0 host imports
moon check --deny-warn
moon test --target wasm-gc
moon test --target js
moon test --target native
```

### Bidirectional Interoperability Against `google/liblc3`

- **Decoder differential suite (`differential_test.mbt`)**: 11 streams encoded by `elc3` and decoded by `dlc3` (8-48 kHz, 7.5/10 ms, high-rate LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 11 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **Encoder interoperability suite (`interop_test.mbt`)**: 13 scenarios cross-validated against `elc3` and decoded by `dlc3` (8-48 kHz, 7.5/10 ms, LSB mode, stereo, 48->16 kHz downsampling, transient bursts, silence, voiced LTPF). All 13 decode with `0` errors; 11/13 are **100.0% byte-for-byte identical** to `elc3`, and the remaining 2 (`sr48k_7m5_128k_mono`, `sr48k_10m_160k_stereo`) match 97.67% and >99% of bytes respectively with SNR within 0.01 dB of `liblc3`.

### Performance Summary (`0.2.0`, Node v22.20.0)

See [BENCHMARK.md](BENCHMARK.md) for full methodology, raw tables, and backend trade-offs:

| Backend | Artifact | Encode RTF (Speed) | Decode RTF (Speed) | End-to-end `cmd/bench` (11.5 s audio) |
| :--- | :---: | :---: | :---: | :---: |
| `wasm-gc` (Node v22) | 289,902 B (0 imports) | 0.0057-0.0239 (41.8x-175.8x RT) | 0.0019-0.0076 (131.3x-536.1x RT) | 173.15 ms (`_start` only) |
| `native` (release) | 1,106,432 B | - | - | 234.52 ms (incl. spawn) |
| `js` (Node v22) | 482,038 B | 0.0847-0.2127 (4.7x-11.8x RT) | 0.0044-0.0094 (106.2x-226.1x RT) | 1972.60 ms (incl. startup) |

## Browser Wasm-GC Audio Playground

Serve `docs/` over HTTP (e.g. `python -m http.server 8765 --directory docs` or GitHub Pages) in a WebAssembly GC-capable browser (Chrome 119+ / Edge 119+ / Firefox 120+ / Safari 18.2+) to encode/decode test signals, local `.wav`, or external `.lc3` files with adjustable bitrate, frame duration, and simulated PLC packet loss.

## Documentation

- [goal.md](goal.md) - `0.1.0` and `0.2.0` engineering milestones and acceptance evidence
- [PROPOSAL.md](PROPOSAL.md) - Hackathon proposal summary
- [BENCHMARK.md](BENCHMARK.md) - Multi-target RTF benchmark report
- [CHANGELOG.md](CHANGELOG.md) - Release history

## References & Attribution

This library implements the Bluetooth SIG LC3 v1.0 / ETSI TS 103 634 standard. Algorithmic structure, normative lookup tables, and bidirectional reference tests are ported/adapted from and cross-checked against:

- **google/liblc3** - https://github.com/google/liblc3 (Copyright 2022 Google LLC, Apache-2.0)

## License

Licensed under the [Apache License, Version 2.0](LICENSE) (verbatim official text). See [NOTICE](NOTICE) and per-file headers for attribution details.
