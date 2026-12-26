#!/bin/bash
# build/Omapeta.app を組み立てて署名する。
set -euo pipefail
cd "$(dirname "$0")/.."

identity="Omapeta Dev"
app="build/Omapeta.app"

swift build -c release --product Omapeta

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/Omapeta "$app/Contents/MacOS/Omapeta"
cp scripts/Info.plist "$app/Contents/Info.plist"

# 同じ証明書で署名すると、ビルドし直してもアクセシビリティの許可が残る。
if security find-certificate -c "$identity" >/dev/null 2>&1; then
    codesign --force --sign "$identity" "$app"
else
    echo "注意: 証明書「$identity」がないので ad-hoc 署名します。ビルドのたびに許可が外れます。" >&2
    codesign --force --sign - "$app"
fi
echo "$app を作りました"
