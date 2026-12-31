#!/bin/bash
# Gets TinyASR, which writes down Hindi and Telugu on the phone, and builds it for the iPhone. Needs Rust (rustup).
# Goes into build/voice, not into git. Does nothing when it is already there.
set -euo pipefail
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
commit=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
cd "$(dirname "$0")/.."
mkdir -p build/voice
cd build/voice
[ "$(cat done 2>/dev/null)" = "$commit" ] && exit 0
echo "Getting the voice packs…"
[ -d source ] || git init -q source
(
  cd source
  git remote get-url origin >/dev/null 2>&1 || git remote add origin https://github.com/dkaraush/tinyasr.git
  git sparse-checkout set --no-cone /Cargo.toml /LICENSE /include/ /src/ \
    /models/hi-mr-ur.tzf.gz /models/ta-te-kn-ml.tzf.gz /models/silero_vad.onnx.gz
  git fetch -q --depth 1 --filter=blob:none origin "$commit"
  git checkout -q --force "$commit"
  rustup target add aarch64-apple-ios >/dev/null 2>&1
  IPHONEOS_DEPLOYMENT_TARGET=26.0 cargo build -q --release --features c-api --target aarch64-apple-ios
)
mkdir -p include lib VoicePacks
cp source/include/tinyasr.h include/
printf 'module TinyASR {\n  header "tinyasr.h"\n  export *\n}\n' > include/module.modulemap
cp source/target/aarch64-apple-ios/release/libtinyasr.a lib/
gunzip -c source/models/hi-mr-ur.tzf.gz > VoicePacks/hi.tzf
gunzip -c source/models/ta-te-kn-ml.tzf.gz > VoicePacks/te.tzf
gunzip -c source/models/silero_vad.onnx.gz > VoicePacks/vad.onnx
cp source/LICENSE VoicePacks/TinyASR-LICENSE.txt
echo "$commit" > done
