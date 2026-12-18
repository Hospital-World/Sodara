#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SODARA_BUILD:=$HOME/Library/Caches/SodaraBuild}"
export SODARA_BUILD
root="$SODARA_BUILD"
app="$root/dist/Sodara.app"
contents="$app/Contents"
res="$contents/Resources"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$res/small" "$res/licenses" "$root/build/icon-cache"
cp "$root/build/release-swift/release/Sodara" "$root/build/SodaraOCR" "$contents/MacOS/"
xcrun strip -S -x "$contents/MacOS/Sodara"
cp "$root/deps/libonnxruntime.1.dylib" "$contents/Frameworks/"
for lib in "$root"/llama/bin/*.1.dylib; do
    target="$contents/Frameworks/$(basename "$lib")"
    cp -L "$lib" "$target"
    if otool -l "$target" | grep -F "path $root/llama/bin " >/dev/null; then
        install_name_tool -delete_rpath "$root/llama/bin" "$target"
    fi
done
cp resources/manifests/models.json "$res/"
cp resources/licenses/* "$res/licenses/"
cp "$root"/cache/small/{det,rec}.{onnx,yml} "$res/small/"
python3 scripts/plist.py "$contents/Info.plist"
swift -module-cache-path "$root/build/icon-cache" scripts/icon.swift "$root/build/Sodara.iconset"
cp "$root/build/Sodara.iconset/icon_256x256@2x.png" "$res/SodaraMark.png"
cp "$root/build/SodaraMenuTemplate.png" "$root/build/SodaraMenuTemplate@2x.png" "$res/"
iconutil -c icns "$root/build/Sodara.iconset" -o "$res/SodaraFold.icns"
id="${SODARA_SIGN_IDENTITY:--}"
for component in "$contents"/Frameworks/*.dylib "$contents/MacOS/SodaraOCR" "$app"; do
    if [ "$id" = '-' ]; then
       codesign --force --timestamp=none --sign - "$component"
    else
       codesign --force --timestamp --options runtime --sign "$id" "$component"
    fi
done
codesign --verify --strict --deep "$app"
echo "$app"
