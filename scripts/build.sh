#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SODARA_BUILD:=$HOME/Library/Caches/SodaraBuild}"
mkdir -p "$SODARA_BUILD"
export SODARA_BUILD="$(cd "$SODARA_BUILD" && pwd -P)"
case "$SODARA_BUILD/" in "$PWD/"*) echo 'Choose an external SODARA_BUILD directory.';exit 2;; esac
export LC_ALL=en_US.UTF-8
python3 scripts/dependencies.py
python3 scripts/fetch-model.py small
scripts/llama.sh
scripts/worker.sh
swift build --scratch-path "$SODARA_BUILD/build/release-swift" --cache-path "$SODARA_BUILD/build/spm" -j 4 -c release
scripts/bundle.sh
