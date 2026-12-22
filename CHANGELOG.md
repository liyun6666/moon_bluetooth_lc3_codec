# Changelog

All notable changes to `liyun6666/moon_bluetooth_lc3_codec` are documented in this file.

## `0.2.1` - 2026-12-22

### Fixed
- Migrated `cmd/wasm_demo/moon.pkg` and `cmd/wasm_demo/main.mbt` from deprecated `link.wasm-gc.exports` / `link.js.exports` (without `pkgtype`) to `pkgtype(kind: "foreign_library")` and `#export_name` attributes, fixing `Error: [0027]` under `moon 0.1.20261207+` with `--deny-warn`.
- Rebuilt `docs/wasm_demo.wasm` (289,902 bytes, 18 exports, 0 imports) from the updated manifest. No library API or codec behavior changes from `0.2.0`.

## `0.2.0` - 2026-12-22

### Added
- **Full Pure-MoonBit LC3 Encoder** (zero C/FFI runtime dependencies):
  - `tables_enc.mbt`: Normative encoder arithmetic bit-cost tables (`tns_order_bits`, `tns_coeffs_bits`, `spectrum_bits`).
  - `bits_enc.mbt`: Dual-end `BitWriter` with 24-bit arithmetic range encoding, carry propagation, and standard `ac_terminate` flushing.
  - `attdet.mbt`: Time-domain transient attack detector (32/48 kHz, 7.5/10 ms).
  - `mdct.mbt`: Forward MDCT (`mdct_forward`) with analysis windowing, delay state management, and downsampling scaling.
  - `energy.mbt` & `bwdet.mbt`: 64-band energy estimation, near-Nyquist flag, and two-stage effective bandwidth detector.
  - `sns.mbt`: Scale factor computation, attack smoothing, 32x8 LF/HF codebook search, forward DCT-16, 4-candidate MPVQ pulse search, enumeration, 38-bit packing, and forward spectral shaping.
  - `tns.mbt`: Sub-divided normalized autocorrelation, Levinson-Durbin LPC recursion, low-bitrate weighting, reflection coefficient quantization, and forward lattice filtering.
  - `ltpf.mbt`: 50 Hz high-pass biquad, 12.8/6.4 kHz resampling, pitch correlation search, fractional-delay pitch refinement, and activation hysteresis.
  - `spec.mbt`: 4-bin log-energy global gain estimation, rate-control bit budgeting, gain adjustment, residual/LSB encoding, and noise factor estimation.
  - `encoder.mbt`: Public `Encoder` (S16/S24/Float64, `disable_ltpf`, `sr_pcm >= sr` downsampling) and `MultiChannelEncoder` (1-8 interleaved channels).
  - `lc3bin.mbt`: Standard `0xCC1C` `.lc3` container writing (`Lc3File::from_pcm_s16`, `Lc3File::to_bytes`) with delay-compensation padding.
- **Bidirectional Interoperability Suite (`interop_test.mbt`)**:
  - 13 scenarios cross-validated against compiled `google/liblc3` (`elc3`/`dlc3`) across 8-48 kHz, 7.5/10 ms, high-rate LSB mode, stereo, 48->16 kHz downsampling, transient bursts, silence, and voiced LTPF (0 decode errors; 11/13 byte-for-byte identical, remaining 2 cases 97.67% and 99.72% matching with SNR parity within 0.01 dB).
- **Runnable End-to-End Demo, Benchmarks & Wasm-GC Playground**:
  - Upgraded `cmd/main` to demonstrate `liblc3` stream decoding, pure-MoonBit encode->`.lc3`->decode roundtrip, compression ratio/SNR metrics, and 2-frame PLC simulation.
  - Added `cmd/bench` and `BENCHMARK.md` with measured RTF across `wasm-gc`, `native`, and `js`.
  - Added `cmd/wasm_demo` (289 KB `wasm-gc`, 0 host imports) and client-side WebAudio playground (`docs/index.html`, `docs/wasm_demo.wasm`).

## `0.1.1` - 2026-12-09

### Fixed
- Replaced abridged `LICENSE` with verbatim official Apache License 2.0 text (201 lines / 11,357 bytes) and added Section 4(b)/(c) upstream `Copyright 2022 Google LLC` attribution headers to all ported source files.

## `0.1.0` - 2026-12-09

### Added
- Initial pure-MoonBit LC3 decoder (`Decoder`, `MultiChannelDecoder`), PLC, `.lc3` parser, WAV codec, CLI demo, multi-target CI, and 11 `google/liblc3` differential tests (`Max Abs Diff <= 1 LSB`, `RMS <= 0.05 LSB`).
