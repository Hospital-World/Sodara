#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SODARA_BUILD:=$HOME/Library/Caches/SodaraBuild}"
root="$(cd "$SODARA_BUILD/dist" && pwd -P)"
case "$root/" in "$PWD/"*) echo "Use an external build directory"; exit 2;; esac
app="$root/Sodara.app"
plist="$app/Contents/Info.plist"
if [[ $# == 0 ]]; then
    suffix=-local
    python3 scripts/verify-release.py "$app"
elif [[ $# == 1 && "$1" == --notarize ]]; then
    : "${SODARA_SIGN_IDENTITY:?Developer ID required}" "${SODARA_NOTARY_PROFILE:?Keychain profile required}"
    suffix=""
    python3 scripts/verify-release.py "$app" --distribution
else
    echo "Usage: scripts/dmg.sh [--notarize]" >&2
    exit 2
fi
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
channel="$(plutil -extract SodaraReleaseChannel raw "$plist" 2>/dev/null || true)"
if plutil -extract SodaraReleaseChannel raw "$plist" >/dev/null 2>&1 && [[ -n "$channel" ]]; then
    version="$version-$channel"
fi
stage="$(mktemp -d "$root/SodaraInstall.XXXXXX")"
mount="$stage/mount"
attached=0
cleanup() {
    if [[ $attached == 1 ]]; then
        hdiutil detach "$mount" || return 1
    fi
    python3 -c 'import os,shutil,sys; p=sys.argv[1]; assert not os.path.ismount(p+"/mount"); shutil.rmtree(p)' "$stage"
}
trap cleanup EXIT
python3 -c 'import ds_store,mac_alias' || { echo "Install scripts/dmg-requirements.txt in your build environment"; exit 1; }
mkdir "$stage/volume" "$mount" "$stage/volume/.background"
ditto "$app" "$stage/volume/Sodara.app"
codesign --verify --strict --deep "$stage/volume/Sodara.app"
ln -s /Applications "$stage/volume/Applications"
cp "$app/Contents/Resources/SodaraFold.icns" "$stage/volume/.VolumeIcon.icns"
swift -module-cache-path "$root/../build/icon-cache" scripts/installer.swift "$stage/volume" "$version" "${suffix#-}"
bg="$stage/volume/.background"
tiffutil -cathidpicheck "$bg/art.png" "$bg/art@2x.png" -out "$bg/Sodara.tiff"
mv "$bg/"*.png "$stage/"
image="Sodara-$version-arm64$suffix.dmg"
dmg="$stage/$image"
volume="Sodara $version"
hdiutil create -volname "$volume" -fs HFS+ -srcfolder "$stage/volume" -format UDRW "$stage/base.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$mount" "$stage/base.dmg"
attached=1
SetFile -a C "$mount"
SetFile -a V "$mount/.VolumeIcon.icns"
python3 scripts/finder-layout.py "$mount" "$volume"
hdiutil detach "$mount"
attached=0
hdiutil convert "$stage/base.dmg" -format UDZO -o "$dmg"
hdiutil verify "$dmg"
if [[ -z "$suffix" ]]; then
    codesign --force --timestamp --sign "$SODARA_SIGN_IDENTITY" "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$SODARA_NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    spctl --assess -t open --context context:primary-signature -v "$dmg"
fi
(cd "$stage"; shasum -a 256 "$image" > "$image.sha256")
mv "$dmg" "$dmg.sha256" "$root/"
echo "$root/$image"
