# Chotu 移动端离线语音合成 SDK

Android 和 iOS 共用 Rust 实现，通过 [ChotuStreamEngine](../crates/chotu-tts-core/src/engine.rs) 合成包含中文、英文和数字的 UTF-8 文本。SDK 可通过回调输出 24 kHz 单声道 Float32 PCM，也可写入 PCM16 WAV 文件。应用负责播放音频。运行时无需联网、WebView、Node.js、Python 或系统 TTS。

## 构建

所有命令从本仓库根目录执行。构建脚本在 Apple Silicon Mac 上验证，使用 Rust 1.95、Node.js 24、Xcode 26.2。Android 使用 JDK 17 或更新版本、Android SDK 和 NDK 28.2.13676358。先设置 `ANDROID_HOME`，也可用 `ANDROID_NDK_HOME` 指定 NDK。需要 Bash、curl、shasum 和 zip。只构建一个平台时只需安装该平台的工具和 Rust 目标。

```sh
rustup target add aarch64-linux-android armv7-linux-androideabi
rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
mobile/build.sh prepare
mobile/build.sh android
mobile/build.sh ios
# 或一次生成独立的 Android 和 iOS SDK
mobile/build.sh all
# 构建 Flutter 专用 FP32 插件
mobile/build.sh flutter
```

首次构建会按目标下载对应的 Chotu v0.3 权重。离线构建可将下表对应文件预置到 `target/mobile/`。构建前按 [SHA-256 清单](weights.sha256) 校验权重，编译表时再次校验权重与两份音色。每个架构只内嵌一份模型。

| 构建命令 | 权重 | 字节数 |
| --- | --- | ---: |
| `prepare`、`android`、`ios`、`all` | [INT8](https://huggingface.co/mlpupil/chotu-v03-bilingual-ckpt/resolve/9ab7b113c027f58de18942243cb70edd2a2a634b/wasm/chotu_v0_3_stream_i8.ctts) · `chotu_v0_3_stream_i8.ctts` | 931,304 |
| `flutter` | [FP32](https://huggingface.co/mlpupil/chotu-v03-bilingual-ckpt/resolve/9ab7b113c027f58de18942243cb70edd2a2a634b/wasm/chotu_v0_3_stream_fp32.ctts) · `chotu_v0_3_stream_fp32.ctts` | 3,414,672 |

构建产物位于 `target/mobile/dist/`。

| 文件 | 内容 |
| --- | --- |
| `chotu-tts.aar` | Android API 24 起，arm64-v8a、armeabi-v7a，JNI、Java、混淆规则和 META-INF 许可说明 |
| `ChotuTTS.xcframework` | iOS 15 起，arm64 真机及 arm64、x86_64 模拟器，静态库与 Objective-C 头文件 |
| `ChotuTTS-NOTICES.txt` | iOS 需要加入 Copy Bundle Resources |
| `ChotuTTS.zip` | XCFramework 和许可说明的压缩包 |

权重、音色和词表均在原生库内。无需复制模型目录或额外的资源 bundle。静态库文件大小包括未链接的对象，包体请比较相同配置的应用构建结果。

## Android

把 AAR 放在 Android 模块的 `libs/` 目录，在该模块的 Gradle `dependencies` 中添加 `implementation files('libs/chotu-tts.aar')`。应用的 ABI 过滤规则决定 APK 实际包含哪些原生库。

```java
import com.chotu.tts.ChotuTts;
import java.io.File;

// 持有一个可重复使用的实例。cacheDir 是应用私有且已经存在的目录。
ChotuTts engine = new ChotuTts();
File output = new File(cacheDir, "paragraph.wav");
engine.synthesize("重庆银行的行长正在看小说。", ChotuTts.WENJING, output, null, result -> {
    if (result == ChotuTts.OK) {
        // 切到播放器的线程后将 output 加入播放队列。
    }
});
```

Java 的 PCM 与完成回调都在合成线程运行。切换音色前可以调用 `engine.cancel()`，最终退出调用 `engine.close()`。实例关闭后不可复用。

## iOS

将 `ChotuTTS.xcframework` 和 `ChotuTTS-NOTICES.txt` 添加到 Xcode 工程。对每个使用 SDK 的应用目标，将静态库加入 Link Binary With Libraries，选择 Do Not Embed，并把许可文件加入 Copy Bundle Resources。

```objc
#import <ChotuTTS.h>

ChotuTTS *engine = [ChotuTTS new];
NSURL *output = [cacheDir URLByAppendingPathComponent:@"paragraph.wav"];
[engine synthesize:@"重庆银行的行长正在看小说。" voice:ChotuVoiceWenjing
            toFile:output pcm:nil completion:^(ChotuResult result) {
    if (result == ChotuResultOK) {
        // output 可以加入 AVQueuePlayer。
    }
}];
```

保留实例引用以便调用 `[engine cancel]` 和 `[engine close]`。PCM 回调运行在合成队列，完成回调在主队列。

## Flutter

执行 `mobile/build.sh flutter` 在 `target/mobile/flutter-native/` 构建双端 FP32 库并组装 Flutter 插件。可运行 `mobile/package_flutter.sh` 复用这个目录中的库。打包时逐个检查 Android 和 iOS 库内嵌的权重，发现混用或缺失时终止。将 `target/mobile/dist/chotu_tts/` 放入 Flutter 项目并配置本地路径依赖。压缩包为 `target/mobile/dist/chotu_tts.zip`。详见 [Flutter 插件用法](../packages/chotu_tts/README.md)。

## 运行约定

- 文静对应 `WENJING` / `ChotuVoiceWenjing`，哲远对应 `ZHEYUAN` / `ChotuVoiceZheyuan`。向合成接口至少提供 WAV 路径、PCM 回调中的一种。PCM 回调返回 false 可取消本次合成。
- 首次有可读音素时加载模型。每次提交最多 8 个 ID，另向前看最多 8 个。超过 160 个字符的内容优先在标点或空格处分段。每个内部片段重置模型，合并成原段落的一个 WAV。
- 结果码 0 表示成功，1 表示无可读内容，2 表示已取消，3 表示无效参数，4 表示合成失败，5 表示文件错误。仅在本次完成回报成功时播放对应文件。无可读内容或失败不会覆盖已有文件。临时文件写在目标目录内，写完后原子重命名。

## 验证

```sh
mobile/build.sh prepare
cargo test --workspace --locked
(cd mobile && cargo fmt --check && cargo test --release --locked && cargo clippy --all-targets --locked -- -D warnings)
node mobile/tests/reference.mjs
(cd packages/chotu-tts-web && npm run typecheck && bun test)
mobile/tests/smoke.sh android
MINIFY=1 mobile/tests/smoke.sh android
mobile/tests/smoke.sh ios
SIMULATOR_ARCH=x86_64 mobile/tests/smoke.sh ios

# 在 mobile/build.sh flutter 之后验证 Flutter 专用 FP32 产物
(cd mobile && cargo test --release --locked --features fp32)
node mobile/tests/flutter_model.mjs
mobile/tests/smoke.sh android flutter
mobile/tests/smoke.sh ios flutter
```

Web 测试需要先安装该包的开发依赖和 Bun。Android 冒烟测试使用 SDK 36 的 D8，在已授权的 ADB 测试机上直接运行 AAR 中的 Java 类及原生库。设备提供 32 位运行环境时才执行 32 位测试。iOS 冒烟测试分别链接真机和模拟器，运行已启动模拟器上的测试程序，可设置 `SIMULATOR_ID`。x86_64 模拟器需要对应运行环境。

`tests/reference.mjs` 用 Web 前端核对 `tests/g2p.tsv`，Rust 测试再逐项比较音素和 ID。长串三声、未收录的人名、生僻字和英文词使用简化规则，不能据此保证所有输入都与 Web 发音相同。合成耗时从提交请求开始，包含首次按需加载和文件写入。实际出声还需要等待播放器准备及音频设备输出。

## 资源来源与分发前检查

- 本仓库源码使用 [MITNC-1.0](../LICENSE)。[NOTICE](../NOTICE) 列出上游 Chotu-TTS v0.3 和 pinyin-pro。
- 两个音色来自 `demo/models/voices/`，词表来自 `demo/models/vocab.json`，拼音与英文读音来自 `demo/data/`。构建时通过 `demo/vendor/pinyin-pro.mjs` 生成汉字和词组表，保留 [pinyin-pro 的 MIT 许可](./LICENSE.pinyin-pro)。
- 上游基座与微调权重来源不同。[双语模型说明](https://huggingface.co/mlpupil/chotu-v03-bilingual-ckpt/blob/9ab7b113c027f58de18942243cb70edd2a2a634b/README.md) 的许可字段为 `other`。对外分发前分别确认微调权重、声音向量、词表与发音数据的使用及再分发授权，保留适用的许可和声明。
