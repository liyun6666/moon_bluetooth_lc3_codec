# `cmd/wasm_demo` — Wasm-GC / JS Audio Playground Bridge

Foreign-library bridge (`pkgtype(kind: "foreign_library")`) exporting scalar `(Int32) -> Int32` functions via `#export_name` with **0 host imports** (4-byte-packed bulk WAV/LC3 transfer, arbitrary-rate `Lc3File::from_wav_auto` / `decode_to_wav_rate`, 16/24/32f WAV export, and `probe_frame` side-info dissection), backing both the reusable Browser/Node ES Module SDK (`docs/lc3.mjs`) and the live WebAudio LC3 workbench (`docs/index.html`, <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>).

```bash
moon build cmd/wasm_demo --target wasm-gc --release
moon build cmd/wasm_demo --target js --release
```
