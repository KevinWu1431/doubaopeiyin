#!/bin/zsh
set -eu
cd "${0:A:h}"
dest="${1:-$PWD/声笺配音.app}"
dest="${dest:a}"
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
compiler=/Library/Developer/CommandLineTools/usr/bin/swiftc
if [[ ! -x "$compiler" || ! -d "$sdk" ]]; then
  compiler="$(xcrun -f swiftc)"
  sdk="$(xcrun --show-sdk-path)"
fi
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
icons="$temp/AppIcon.iconset"
mkdir -p "$icons" "$dest/Contents/MacOS" "$dest/Contents/Resources"
cp Info.plist "$dest/Contents/"
cp -R Web "$dest/Contents/Resources/"

# Only the Finder/Dock icon needs the native macOS tile and margins.
"$compiler" -sdk "$sdk" AppIcon.swift -o "$temp/layout-icon"
"$temp/layout-icon" Web/mark.png "$temp/tile.png"
for n in 16 32 128 256 512; do
  /usr/bin/sips -z "$n" "$n" "$temp/tile.png" --out "$icons/icon_${n}x${n}.png" >/dev/null
  /usr/bin/sips -z $((n*2)) $((n*2)) "$temp/tile.png" --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$icons" -o "$dest/Contents/Resources/AppIcon.icns"
/usr/bin/sips -z 128 128 Web/mark.png --out "$dest/Contents/Resources/Web/mark.png" >/dev/null
cp peiyin "$dest/Contents/Resources/"
compileFor() {
  "$compiler" -sdk "$sdk" -O -target "$1-apple-macosx14.0" App.swift Speech.swift Records.swift CLI.swift -o "$2"
}
exe="$dest/Contents/MacOS/Shengjian"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  lipoTool=/Library/Developer/CommandLineTools/usr/bin/lipo
  if [[ ! -x "$lipoTool" ]]; then lipoTool="$(xcrun -f lipo)"; fi
  compileFor arm64 "$temp/arm64"
  compileFor x86_64 "$temp/x86_64"
  "$lipoTool" -create "$temp/arm64" "$temp/x86_64" -output "$exe"
  "$lipoTool" "$exe" -verify_arch arm64 x86_64
else
  compileFor "$(uname -m)" "$exe"
fi
/usr/bin/codesign -fs - "$dest"
/usr/bin/codesign --verify --strict "$dest"
if [[ "$PWD/peiyin" != "${dest:h}/peiyin" ]]; then
  cp peiyin "${dest:h}/peiyin"
fi
echo "已生成 $dest"
