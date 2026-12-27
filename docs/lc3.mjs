// Copyright 2026 liyun6666
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

/**
 * Zero-dependency Browser & Node.js ES Module SDK wrapping `wasm_demo.wasm`
 * (`liyun6666/moon_bluetooth_lc3_codec`, 0 host imports).
 *
 * Supports:
 * - Encoding 16-bit, 24-bit, or 32/64-bit IEEE float WAV buffers at any sample
 *   rate (including 44.1 kHz, 22.05 kHz, 96 kHz via built-in sinc resampling)
 *   into standard `0xCC1C` `.lc3` containers.
 * - Decoding `.lc3` containers to 16-bit, 24-bit, or 32-bit float WAV buffers
 *   at any output sample rate with optional simulated packet-loss PLC windows.
 * - Zero-synthesis per-frame LC3 side-information inspection (`inspectLc3`).
 */

const BW_NAMES = ["NB", "WB", "SSWB", "SWB", "FB"];

function pushBytesU32(bytes, pushFn) {
  const len = bytes.length;
  let i = 0;
  for (; i + 4 <= len; i += 4) {
    const w = bytes[i] | (bytes[i + 1] << 8) | (bytes[i + 2] << 16) | (bytes[i + 3] << 24);
    pushFn(w | 0, 4);
  }
  if (i < len) {
    let w = 0;
    const rem = len - i;
    for (let k = 0; k < rem; k++) w |= bytes[i + k] << (k * 8);
    pushFn(w | 0, rem);
  }
}

function pullBytesU32(len, getFn) {
  const out = new Uint8Array(len);
  let i = 0;
  for (; i + 4 <= len; i += 4) {
    const w = getFn(i);
    out[i] = w & 0xff;
    out[i + 1] = (w >>> 8) & 0xff;
    out[i + 2] = (w >>> 16) & 0xff;
    out[i + 3] = (w >>> 24) & 0xff;
  }
  if (i < len) {
    const w = getFn(i);
    for (let k = 0; i + k < len; k++) out[i + k] = (w >>> (k * 8)) & 0xff;
  }
  return out;
}

export class Lc3Codec {
  constructor(exports) {
    this.raw = exports;
  }

  /**
   * Load `Lc3Codec` from a `Uint8Array`/`ArrayBuffer` of `wasm_demo.wasm`,
   * a `WebAssembly.Module`, or a URL/Response in browser/fetch environments.
   */
  static async load(source = "./wasm_demo.wasm") {
    let mod;
    if (source instanceof WebAssembly.Module) {
      mod = source;
    } else if (source instanceof ArrayBuffer || ArrayBuffer.isView(source)) {
      const buf = ArrayBuffer.isView(source)
        ? new Uint8Array(source.buffer, source.byteOffset, source.byteLength)
        : source;
      mod = await WebAssembly.compile(buf);
    } else if (
      (typeof source === "string" || source instanceof URL) &&
      typeof process !== "undefined" &&
      process.versions != null &&
      process.versions.node != null &&
      !/^(https?:|blob:|data:)/i.test(String(source))
    ) {
      const { readFile } = await import("node:fs/promises");
      const target =
        source instanceof URL || String(source).startsWith("file:")
          ? new URL(source)
          : source;
      mod = await WebAssembly.compile(await readFile(target));
    } else {
      const resp = typeof source === "string" || source instanceof URL ? await fetch(source) : source;
      if (!resp.ok) throw new Error(`Failed to fetch Wasm module: HTTP ${resp.status}`);
      mod = await WebAssembly.compile(await resp.arrayBuffer());
    }
    const inst = await WebAssembly.instantiate(mod, {});
    return new Lc3Codec(inst.exports);
  }

  /**
   * Encode any WAV byte buffer (16/24-bit PCM or 32/64-bit IEEE float, any sample
   * rate including 44.1 kHz) into a standard `0xCC1C` `.lc3` `Uint8Array`.
   */
  encodeWav(wavBytes, options = {}) {
    const u8 = wavBytes instanceof Uint8Array ? wavBytes : new Uint8Array(wavBytes);
    const frameDurationUs = options.frameDurationUs ?? 10000;
    const bitrate = options.bitrate ?? 64000;
    const sampleRateHz = options.sampleRateHz ?? 0;
    const e = this.raw;
    e.lc3_demo_reset_wav_in();
    pushBytesU32(u8, e.lc3_demo_push_wav_u32);
    const lc3Len = e.lc3_demo_encode_wav_auto(frameDurationUs, bitrate, sampleRateHz);
    if (lc3Len < 0) {
      throw new Error("Lc3Codec.encodeWav failed: invalid WAV input or LC3 configuration");
    }
    return pullBytesU32(lc3Len, e.lc3_demo_get_lc3_u32);
  }

  /**
   * Decode a standard `0xCC1C` `.lc3` `Uint8Array` into a WAV `Uint8Array`.
   */
  decodeLc3ToWav(lc3Bytes, options = {}) {
    const u8 = lc3Bytes instanceof Uint8Array ? lc3Bytes : new Uint8Array(lc3Bytes);
    const bitDepth = options.bitDepth ?? 16;
    const sampleRateHz = options.sampleRateHz ?? 0;
    const dropStart = options.dropStart ?? 0;
    const dropCount = options.dropCount ?? 0;
    const e = this.raw;
    e.lc3_demo_reset_lc3();
    pushBytesU32(u8, e.lc3_demo_push_lc3_u32);
    const decLen = e.lc3_demo_decode_with_plc(dropStart, dropCount);
    if (decLen < 0) {
      throw new Error("Lc3Codec.decodeLc3ToWav failed: invalid or unsupported .lc3 container");
    }
    const wavLen = e.lc3_demo_build_wav_rate(sampleRateHz, bitDepth);
    if (wavLen < 0) {
      throw new Error("Lc3Codec.decodeLc3ToWav failed: invalid target WAV sample rate or bit depth");
    }
    return {
      wavBytes: pullBytesU32(wavLen, e.lc3_demo_get_wav_u32),
      sampleRate: sampleRateHz > 0 ? sampleRateHz : e.lc3_demo_get_header_sr(),
      codedSampleRate: e.lc3_demo_get_header_sr(),
      channels: e.lc3_demo_get_header_ch(),
      bitrate: e.lc3_demo_get_header_bitrate(),
      frameDurationUs: e.lc3_demo_get_header_dt_us(),
      frames: e.lc3_demo_get_frame_count(),
      plcCount: e.lc3_demo_get_plc_count(),
    };
  }

  /**
   * Dissect a `.lc3` container and every frame's side-information without synthesis.
   */
  inspectLc3(lc3Bytes) {
    const u8 = lc3Bytes instanceof Uint8Array ? lc3Bytes : new Uint8Array(lc3Bytes);
    const e = this.raw;
    e.lc3_demo_reset_lc3();
    pushBytesU32(u8, e.lc3_demo_push_lc3_u32);
    // Probe frame 0 first or parse header via a 0-drop header check
    if (u8.length < 18 || (u8[0] | (u8[1] << 8)) !== 0xcc1c) {
      throw new Error("Lc3Codec.inspectLc3: invalid 0xCC1C magic");
    }
    const rd16 = (o) => u8[o] | (u8[o + 1] << 8);
    const hdrSize = rd16(2);
    const header = {
      sampleRate: rd16(4) * 100,
      bitrate: rd16(6) * 100,
      channels: rd16(8),
      frameDurationUs: rd16(10) * 10,
      totalSamples: (rd16(14) | (rd16(16) << 16)) >>> 0,
    };
    let pos = hdrSize;
    let blockCount = 0;
    while (pos + 2 <= u8.length) {
      const n = rd16(pos);
      pos += 2 + n;
      if (pos > u8.length) break;
      blockCount++;
    }
    const frames = [];
    for (let f = 0; f < blockCount; f++) {
      const chInfos = [];
      for (let c = 0; c < header.channels; c++) {
        const fb = e.lc3_demo_probe_frame(f, c);
        if (fb < 0) throw new Error(`Corrupted LC3 frame #${f} ch #${c}`);
        const bwIdx = e.lc3_demo_probe_get_bw();
        chInfos.push({
          channel: c,
          frameBytes: fb,
          bandwidth: BW_NAMES[bwIdx] || "FB",
          nyquistHz: e.lc3_demo_probe_get_nyquist(),
          globalGainIndex: e.lc3_demo_probe_get_gain(),
          lsbMode: e.lc3_demo_probe_get_lsb() !== 0,
          lastNonzeroTuple: e.lc3_demo_probe_get_nq(),
          tnsOrder0: e.lc3_demo_probe_get_tns_ord0(),
          pitchPresent: e.lc3_demo_probe_get_pitch_present() !== 0,
          ltpfActive: e.lc3_demo_probe_get_ltpf_active() !== 0,
          pitchHz: e.lc3_demo_probe_get_pitch_hz_x100() / 100,
          snsLfCb: e.lc3_demo_probe_get_sns_lf(),
          snsHfCb: e.lc3_demo_probe_get_sns_hf(),
        });
      }
      frames.push({ index: f, channels: chInfos });
    }
    return { header, frames };
  }
}
