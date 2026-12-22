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
  - End-to-end demo (`cmd/main`), multi-target benchmark (`cmd/bench`, `BENCHMARK.md`), and client-side Wasm-GC WebAudio playground (`cmd/wasm_demo`, `docs/index.html`)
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

Encode PCM into a standard `.lc3` binary container and decode back to WAV:

```moonbit nocheck
///|
fn transcode_roundtrip(
  pcm : FixedArray[Int32],
) -> Bytes raise @moon_bluetooth_lc3_codec.Lc3Error {
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
    Dt10m,
    Sr16k,
    32000,
    1,
    pcm,
  )
  let parsed = @moon_bluetooth_lc3_codec.Lc3File::parse(lc3.to_bytes())
  parsed.decode_to_wav()
}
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

See [BENCHMARK.md](BENCHMARK.md) for full methodology and raw tables:

- **`wasm-gc` (289,902 bytes, 0 host imports)**: encode `41.8x-175.8x RT` (`RTF 0.0057-0.0239`), decode `131.3x-536.1x RT` (`RTF 0.0019-0.0076`).
- **End-to-end `cmd/bench` (11.5 s audio, enc+dec)**: `wasm-gc` `173.15 ms` (`_start`), `native` release `234.52 ms` (incl. process spawn), `js` `1972.60 ms` (incl. Node startup).

## Browser Wasm-GC Audio Playground

Open `docs/index.html` over HTTP (e.g. `python -m http.server 8765 --directory docs` or GitHub Pages) in a WebAssembly GC-capable browser (Chrome 119+ / Edge 119+ / Firefox 120+ / Safari 18.2+) to encode/decode test signals, local `.wav`, or external `.lc3` files with adjustable bitrate, frame duration, and simulated PLC packet loss.

## References & Attribution

This library implements the Bluetooth SIG LC3 v1.0 / ETSI TS 103 634 standard. Algorithmic structure, normative lookup tables, and bidirectional reference tests are ported/adapted from and cross-checked against:

- **google/liblc3** - <https://github.com/google/liblc3> (Copyright 2022 Google LLC, Apache-2.0)

## License

Licensed under the [Apache License, Version 2.0](LICENSE) (verbatim official text). See [NOTICE](NOTICE) and per-file headers for attribution details.
