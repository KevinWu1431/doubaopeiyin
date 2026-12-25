#!/bin/zsh
set -eu
cd "${0:A:h}"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
dir="${1:-$PWD/dist}"
dir="${dir:a}"
mkdir -p "$dir"
base="doubaopeiyin-$version-macOS-universal.dmg"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
mkdir -p "$temp/image"
UNIVERSAL=1 ./build.command "$temp/声笺配音.app"
mv "$temp/声笺配音.app" "$temp/image/"
ln -s /Applications "$temp/image/Applications"
cp LICENSE "$temp/image/LICENSE.txt"
cp INSTALL.txt "$temp/image/安装说明.txt"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "声笺配音 $version" -srcfolder "$temp/image" "$dir/$base"
hdiutil verify -quiet "$dir/$base"
cd "$dir"
shasum -a 256 "$base" > "$base.sha256"
echo "已验证 $dir/$base"
