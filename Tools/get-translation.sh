#!/bin/bash
# Gets what the Mac app needs to understand Hindi and Telugu: AI4Bharat's IndicTrans2 and the program that runs it. Optional,
# like voice itself. Needs CMake and Ninja, and downloads about 900 MB once. Goes into build/translate, not into git.
set -euo pipefail
export PATH="/opt/homebrew/bin:$PATH"
runtime=9682411cc1fe1251617838ea02e70fa91112159b   # CTranslate2 4.9.5
pieces=31646a467d2051eb904e0b45de3a73e91fe1c1e3    # sentencepiece 0.2.1
model=524aade4f724dccbc6cd5ffb5e3c5c832a2baee4
sum=a88c1c56918d267c4003279b2b3d4ed47f7e18a859d38ebb8491da6c422e4de8
cd "$(dirname "$0")/.."
tool="$PWD/Tools/Translate"
version="$runtime $pieces $model $(cat "$tool"/* | shasum | cut -c1-40)"
mkdir -p build/translate/sources build/translate/model
cd build/translate
[ "$(cat done 2>/dev/null)" = "$version" ] && exit 0
command -v cmake >/dev/null && command -v ninja >/dev/null || { echo "This needs CMake and Ninja: brew install cmake ninja"; exit 1; }
echo "Getting Hindi and Telugu…"
source() { # name, address, commit
  [ -d "sources/$1" ] || git init -q "sources/$1"
  git -C "sources/$1" fetch -q --depth 1 "$2" "$3"
  git -C "sources/$1" checkout -q --force FETCH_HEAD
  git -C "sources/$1" submodule update -q --init --recursive --depth 1
}
source CTranslate2 https://github.com/OpenNMT/CTranslate2.git "$runtime"
source sentencepiece https://github.com/google/sentencepiece.git "$pieces"
cmake -G Ninja -S "$tool" -B out -DSOURCES="$PWD/sources" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 >out.log 2>&1
ninja -C out translate >>out.log 2>&1 || { echo "The build failed. All of it is in $PWD/out.log"; exit 1; }
address="https://huggingface.co/adalat-ai/ct2-rotary-indictrans2-indic-en-dist-200M/resolve/$model/indic-en-200m-ct2/ctranslate2_model"
if [ "$(shasum -a 256 model/model.bin 2>/dev/null | cut -c1-64)" != "$sum" ]; then
  curl -fL --progress-bar -o model/model.bin "$address/model.bin"
  [ "$(shasum -a 256 model/model.bin | cut -c1-64)" = "$sum" ] || { echo "The download is not what it should be"; exit 1; }
fi
mkdir -p Translate
for file in config.json source_vocabulary.json target_vocabulary.json; do curl -fsSL -o "Translate/$file" "$address/$file"; done
curl -fsSL -o Translate/pieces.model "$address/vocab/model.SRC"
(cd Translate && shasum -a 256 -c "$tool/downloads.sha256" >/dev/null) || { echo "A download is not what it should be"; exit 1; }
curl -fsSL -o Translate/IndicTrans2-LICENSE.txt https://raw.githubusercontent.com/AI4Bharat/IndicTrans2/main/LICENSE
cp sources/CTranslate2/LICENSE Translate/CTranslate2-LICENSE.txt
cp sources/sentencepiece/LICENSE Translate/sentencepiece-LICENSE.txt
out/translate --shrink model/model.bin Translate/model.bin
cp out/translate Translate/translate
[ "$(printf 'hi\tनीचे स्क्रॉल करो\n' | Translate/translate Translate | tail -1)" = " Scroll down" ] || { echo "It does not translate"; exit 1; }
echo "$version" > done
