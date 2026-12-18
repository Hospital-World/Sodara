#!/bin/bash
set -euo pipefail
root="${SODARA_BUILD:-$HOME/Library/Caches/SodaraBuild}"
src="$root/deps/llama.cpp-1.2.0"
# Avoid embedding the builder's home directory in native assertion messages.
map="-ffile-prefix-map=$root=."
cmake -S "$src" -B "$root/llama" -DCMAKE_OSX_DEPLOYMENT_TARGET=14.4 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DLLAMA_BUILD_MTMD=ON -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DLLAMA_OPENSSL=OFF -DGGML_BLAS=ON -DGGML_CCACHE=OFF -DCMAKE_CXX_FLAGS="-Wno-deprecated-declarations $map" -DCMAKE_C_FLAGS="$map" -DCMAKE_OBJC_FLAGS="$map" -DCMAKE_OBJCXX_FLAGS="$map"
cmake --build "$root/llama" --target mtmd -j 5
