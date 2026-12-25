#!/bin/zsh
set -eu
cd "${0:A:h:h}"
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
compiler=/Library/Developer/CommandLineTools/usr/bin/swiftc
if [[ ! -x "$compiler" || ! -d "$sdk" ]]; then
  compiler="$(xcrun -f swiftc)"
  sdk="$(xcrun --show-sdk-path)"
fi
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
"$compiler" -sdk "$sdk" Speech.swift Tests/Core.swift -o "$sandbox/core"
"$sandbox/core"
root="$sandbox/Preview.app"
mkdir -p "$root/Contents/MacOS" "$root/Contents/Resources"
cp -R Web "$root/Contents/Resources/"
cp Info.plist "$root/Contents/"
/usr/bin/plutil -replace CFBundleIdentifier -string local.peiyin.Offlinetest "$root/Contents/Info.plist"
"$compiler" -sdk "$sdk" -D PREVIEW App.swift Speech.swift Records.swift CLI.swift Tests/UI.swift -o "$root/Contents/MacOS/Shengjian"
export TEST_DATA="$sandbox"
cp Tests/*.jsonl "$sandbox/"
"$root/Contents/MacOS/Shengjian"
"$root/Contents/MacOS/Shengjian" --cli -t '离线测试。' --srt -o "$sandbox/离线.wav" --json
[[ -s "$sandbox/离线.wav" && -s "$sandbox/离线.srt" ]]
