# `cmd/wasm_demo` — Wasm-GC / JS Audio Playground Bridge

Foreign-library bridge (`pkgtype(kind: "foreign_library")`) exporting 18 scalar `(Int32) -> Int32` functions via `#export_name` with **0 host imports**, powering the client-side browser WebAudio LC3 playground (`docs/index.html`, live at <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>) and per-profile RTF measurements.

```bash
moon build cmd/wasm_demo --target wasm-gc --release
moon build cmd/wasm_demo --target js --release
```
