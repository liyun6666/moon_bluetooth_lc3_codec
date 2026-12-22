# Benchmark Report (`0.2.0`)

Reproducible performance measurements for `liyun6666/moon_bluetooth_lc3_codec` (`0.2.0`, zero C/FFI runtime dependencies).

## Test Environment

- **Toolchain**: `moon 0.1.20261023` (`--release`)
- **OS**: Windows
- **Wasm-GC / JS Runtime**: Node.js `v22.20.0`
- **Artifacts**:
  - `cmd/wasm_demo` (`wasm-gc`, release): `289,902` bytes (`0` host imports)
  - `cmd/wasm_demo` (`js`, release): `482,038` bytes
  - `cmd/bench` (`native`, release): `1,106,432` bytes

> Note: RTF (Real-Time Factor) = processing time / audio duration. Values below `1.0` are faster than real time.

## Per-Profile Encode & Decode RTF (500 frames per profile, 20-frame warmup)

### `wasm-gc` (Node v22.20.0)

| Profile | Audio Duration | Encode Time | Encode RTF | Encode Speed | Decode Time | Decode RTF | Decode Speed |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 35.26 ms | 0.0071 | 141.8x RT | 9.33 ms | 0.0019 | 536.1x RT |
| `sr16k_10m_32k_mono` | 5000 ms | 29.64 ms | 0.0059 | 168.7x RT | 12.03 ms | 0.0024 | 415.7x RT |
| `sr16k_7m5_32k_mono` | 3750 ms | 21.33 ms | 0.0057 | 175.8x RT | 7.76 ms | 0.0021 | 483.2x RT |
| `sr32k_10m_64k_mono` | 5000 ms | 51.42 ms | 0.0103 | 97.2x RT | 24.26 ms | 0.0049 | 206.1x RT |
| `sr48k_10m_96k_mono` | 5000 ms | 42.09 ms | 0.0084 | 118.8x RT | 19.61 ms | 0.0039 | 255.0x RT |
| `sr48k_10m_160k_stereo` | 5000 ms | 119.48 ms | 0.0239 | 41.8x RT | 38.09 ms | 0.0076 | 131.3x RT |

### `js` (Node v22.20.0)

| Profile | Audio Duration | Encode Time | Encode RTF | Encode Speed | Decode Time | Decode RTF | Decode Speed |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 571.52 ms | 0.1143 | 8.7x RT | 39.45 ms | 0.0079 | 126.7x RT |
| `sr16k_10m_32k_mono` | 5000 ms | 423.60 ms | 0.0847 | 11.8x RT | 22.12 ms | 0.0044 | 226.1x RT |
| `sr16k_7m5_32k_mono` | 3750 ms | 337.74 ms | 0.0901 | 11.1x RT | 33.39 ms | 0.0089 | 112.3x RT |
| `sr32k_10m_64k_mono` | 5000 ms | 502.80 ms | 0.1006 | 9.9x RT | 35.39 ms | 0.0071 | 141.3x RT |
| `sr48k_10m_96k_mono` | 5000 ms | 564.20 ms | 0.1128 | 8.9x RT | 37.97 ms | 0.0076 | 131.7x RT |
| `sr48k_10m_160k_stereo` | 5000 ms | 1063.49 ms | 0.2127 | 4.7x RT | 47.08 ms | 0.0094 | 106.2x RT |

All checksums match identically between `wasm-gc` and `js` across all 6 profiles (`5500/1063050`, `102996/720413`, `80995/7969438`, `79581/718571`, `79581/611732`, `11000/5004009`).

## End-to-End `cmd/bench` Comparison (6 profiles x 200 frames = 11.5 s audio, enc + dec)

| Target | Measurement Scope | Median Time | RTF | Real-Time Speed |
| :--- | :--- | :---: | :---: | :---: |
| `wasm-gc` (Node v22) | `_start()` only (excludes module compile) | 173.15 ms | 0.0151 | 66.4x RT |
| `native` (release `.exe`) | Full subprocess execution (includes spawn) | 234.52 ms | 0.0204 | 49.0x RT |
| `js` (Node v22) | Full `node` subprocess (includes startup) | 1972.60 ms | 0.1715 | 5.8x RT |

## Observations & Limitations

- **`wasm-gc` is the recommended browser target**: 0 host imports, 290 KB uncompressed binary, 41.8x-175.8x real-time encoding and 131.3x-536.1x real-time decoding.
- **`js` encoder overhead**: The JS backend encodes ~8.9x-16.2x slower than `wasm-gc` while decoding remains 106x-226x real time. The encoder path uses `Int64` accumulation in LTPF correlation/HP50 filtering and spectral gain estimation, which incurs emulation overhead in JavaScript.
- **No direct C `liblc3` speed comparison reported here**: This report measures only the three pure-MoonBit compilation targets without comparing against native SIMD-optimized C (`liblc3` NEON/MVE).
- **Reproduce**:
  ```bash
  moon run cmd/bench --release
  moon build cmd/wasm_demo --target wasm-gc --release
  moon build cmd/wasm_demo --target js --release
  ```
