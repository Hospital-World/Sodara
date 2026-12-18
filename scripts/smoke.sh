#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(cd "$SODARA_BUILD" && pwd -P)"
case "$root/" in "$PWD/"*) echo 'Choose an external SODARA_BUILD directory.';exit 2;; esac
suite="$root/build/Check.app"
mkdir -p "$suite/Contents/MacOS"
cp -R "$root/dist/Sodara.app/Contents/" "$suite/Contents/"
# Keep test preferences separate from the installed app.
plutil -replace CFBundleIdentifier -string "app.sodara.smoke.$(uuidgen)" "$suite/Contents/Info.plist"
swiftc -parse-as-library -module-cache-path "$root/build/smoke-modules" -o "$suite/Contents/MacOS/Sodara" \
    packages/{ModelManager,DocumentCore,ExportKit,SodaraUI}/*.swift apps/sodara-macos/{Workspace,Review,ModelSettings,Studio,ExportPanel,JSONInspector}.swift \
    scripts/smoke.swift
if [[ "$#" -gt 0 ]]; then
    runner="$suite/Contents/MacOS/Sodara"
    if [[ "$1" = "--network" ]]; then
        mkdir -p "$root/samples"
        "$runner" "$root/samples" --network
    else
        /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound)' "$runner" "$root/samples" "$@"
    fi
fi
