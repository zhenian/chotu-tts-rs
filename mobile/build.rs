use std::{env, process::Command};

fn main() {
    let variant = if cfg!(feature = "fp32") { "fp32" } else { "i8" };
    let model = format!("chotu_v0_3_stream_{variant}.ctts");
    println!("cargo:rerun-if-changed=../target/mobile/{model}");
    for path in [
        "lexicon.mjs",
        "weights.sha256",
        "../demo/g2p.js",
        "../demo/vendor/pinyin-pro.mjs",
        "../demo/data",
        "../demo/models/vocab.json",
        "../demo/models/voices",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    let status = Command::new("node")
        .arg("lexicon.mjs")
        .arg(env::var_os("OUT_DIR").unwrap())
        .arg(model)
        .status()
        .expect("install Node.js 20+ to prepare the offline tables");
    assert!(
        status.success(),
        "check the {variant} weights in target/mobile"
    );
}
