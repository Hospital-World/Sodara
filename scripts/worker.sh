#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="${SODARA_BUILD:-$HOME/Library/Caches/SodaraBuild}"
deps="$root/deps"
llama="$deps/llama.cpp-1.2.0"
mkdir -p "$root/build"
clang++ -mmacosx-version-min=14.4 -std=c++17 -O2 -I"$deps" -I"$llama/ggml/include" -I"$llama/include" -I"$llama/tools/mtmd" -Ipackages/OCREngine packages/OCREngine/Standard.cpp packages/VLEngine/Enhanced.cpp "$deps/libonnxruntime.1.dylib" -L"$root/llama/bin" -lmtmd -lllama -lggml -lggml-base -Wl,-rpath,@executable_path/../Frameworks -o "$root/build/SodaraOCR"
