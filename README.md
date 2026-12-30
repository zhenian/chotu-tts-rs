# chotu-tts-rs

[中文说明](./README.zh-CN.md) · [Live Demo (GitHub Pages)](https://tyrchen.github.io/chotu-tts-rs/) · [Live Demo (HF Space)](https://huggingface.co/spaces/mlpupil/chotu-tts-bilingual) · [Model Weights (HF)](https://huggingface.co/mlpupil/chotu-v03-bilingual-ckpt) · [Public Dataset (HF)](https://huggingface.co/datasets/mlpupil/chotu-v03-bilingual-lance)

**Sub-1 MB zero-backend Chinese + English streaming neural TTS** powered by a **`64 KB` pure-Rust `wasm32 + simd128` engine** (zero ONNX Runtime, zero `libm`, `#![forbid(unsafe_code)]`) paired with **`909 KB` compact quantized weights**.

Strictly compatible with upstream [`KingNish24/chotu-tts` v0.3](https://github.com/KingNish24/chotu-tts) (`0-byte vocab.json diff`, 10 external `896 B` voices: 8 original English voices + 2 Mandarin/code-switching voices `zf_wenjing` & `zm_zheyuan`).

---

## Why `chotu-tts-rs`?

Shipping a `< 1 MB` TTS model in the browser via generic `onnxruntime-web` still forced users to download a **`14.5 MB` WASM runtime** — 14× larger than the model itself. `chotu-tts-rs` compiles the entire Chotu-TTS v0.3 streaming predictor, 512-point FFT, and DSP ConvNeXt-FiLM vocoder directly into a dedicated **63.6 KB** WebAssembly SIMD128 binary:

| Metric | ONNX Runtime Web | `chotu-tts-rs` (Pure Rust WASM SIMD) | Improvement |
| :--- | :---: | :---: | :---: |
| **WASM Engine Binary** | `14,501 KB` (`14.2 MB`) | **`63.6 KB`** (`~27 KB` gzipped) | **`228×` smaller** |
| **JS Glue** | `76.7 KB` | **`9.5 KB`** | **`8×` smaller** |
| **Model Weights (INT8)** | `969.2 KB` (`int8_min.onnx`) | **`909.5 KB`** (`.ctts`) + optional `3.33 MB` FP32 lossless | Smaller + lossless option |
| **Engine + Model First Load** | `15.55 MB` | **`0.98 MB`** (`< 1 MB`) | **`15.8×` smaller** |
| **Browser Latency / Speed (Chrome)** | `8–10 ms` / `52× RT` | **`9–11 ms` TTFA / `40–45× RT`** (Native Rust: **`75.6× RT`**) | Instant real-time streaming |
| **Numerical Parity (FP32 vs PyTorch)** | — | **`corr = 0.999996`** (INT8 log-spec `corr = 0.993`) | Zero quality loss |
| **Safety & Dependencies** | C++ / Emscripten | **`#![forbid(unsafe_code)]`**, **0 runtime crates**, **0 `libm` funcs** | Clean & auditable |

---

## Repository Layout

```text
chotu-tts-rs/
├── crates/chotu-tts-core/      # Zero-dep pure-Rust streaming inference engine (native + 64 KB wasm32+simd128)
├── packages/chotu-tts-web/     # TypeScript browser SDK (ChotuTTS, BilingualG2P, Web Audio limiter, WAV export)
├── demo/                       # Zero-backend static web demo (powers the Hugging Face Space)
├── python/                     # Bilingual G2P frontend, .pt -> .ctts exporter, and standalone ONNX runner
└── training/                   # Full v13_s2_clean training & voice fine-tuning recipe on tyrchen/tensa
```

---

## Quick Start

For offline Android and iOS builds, see [Mobile SDKs](./mobile/README.md).

### 1. Browser TypeScript SDK (`chotu-tts-web`)

```bash
npm install chotu-tts-web
```

```ts
import { ChotuTTS } from "chotu-tts-web";

const tts = await ChotuTTS.create({ precision: "i8" }); // 64 KB bundled WASM + 909 KB weights

// Stream directly to browser speakers (< 10 ms time-to-first-audio)
await tts.speak("我们用 Rust 在浏览器里运行不到 1 MB 的中英双语流式语音合成。", {
  voice: "zf_wenjing",
});

// Or consume raw 24 kHz PCM chunks incrementally
for await (const chunk of tts.stream("Hello from pure Rust WebAssembly SIMD!", { voice: "af_heart" })) {
  console.log(chunk.chunkIdx, chunk.pcm.length, chunk.ttfaMs);
}
```

### 2. Rust Core (`chotu-tts-core`)

```bash
cargo add chotu-tts-core
```

```rust
use chotu_tts_core::ChotuStreamEngine;

let mut engine = ChotuStreamEngine::from_bytes(&ctts_bytes)?;
engine.reset();
let pcm_24khz: Vec<f32> = engine.step(&phoneme_window, &voice_vec_224, commit_len)?;
```

Build the 64 KB `wasm32 + simd128` bundle locally:

```bash
rustup target add wasm32-unknown-unknown
make build-wasm
```

### 3. Run the Static Demo Locally

```bash
make demo
# Open http://127.0.0.1:8787
```

### 4. Export Your Own Upstream `.pt` Checkpoint to `.ctts`

```bash
uv run --with torch --with numpy \
  python3 python/export_ctts_bin.py \
    --ckpt chotu_v03_bilingual_v13_s2_clean.pt \
    --out chotu_v0_3_stream_i8.ctts
```

### 5. Training & Custom Voices

GPU training (Apple Silicon Metal & NVIDIA CUDA) lives in the standalone Rust trainer [`training/chotu-tts-train/`](./training/chotu-tts-train/), powered by [`tensa`](https://crates.io/crates/tensa) (`tensa-audio-train` for differentiable Multi-Resolution STFT / Log-Mel losses). See [`training/README.md`](./training/README.md) for the exact `v13_s2_clean` recipe (frozen upstream vocoder + native `dur_head` pause calibration) and public 14.7 h dataset links.

---

## Credits & License

- Built on the upstream [`KingNish24/chotu-tts`](https://github.com/KingNish24/chotu-tts) v0.3 architecture (Apache-2.0); see [NOTICE](./NOTICE).
- Trained in pure Rust with [`tyrchen/tensa`](https://github.com/tyrchen/tensa).
- Licensed under the **MIT + NO CLAUDE License (`MITNC-1.0`)** — see [LICENSE](./LICENSE).
