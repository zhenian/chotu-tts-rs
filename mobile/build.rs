use std::{env, process::Command};

fn main() {
    for path in [
        "lexicon.mjs",
        "../demo/g2p.js",
        "../demo/vendor/pinyin-pro.mjs",
        "../demo/data",
        "../demo/models/vocab.json",
        "../demo/models/voices",
        "../target/mobile/chotu_v0_3_stream_i8.ctts",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    let status = Command::new("node")
        .arg("lexicon.mjs")
        .arg(env::var_os("OUT_DIR").unwrap())
        .status()
        .expect("install Node.js 20+ to prepare the offline tables");
    assert!(
        status.success(),
        "run mobile/build.sh prepare to check the model"
    );
}
