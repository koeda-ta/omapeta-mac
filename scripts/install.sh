#!/bin/bash
# ビルドして /Applications に入れ、起動する。
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh
pkill -x Omapeta || true
rm -rf /Applications/Omapeta.app
cp -R build/Omapeta.app /Applications/
open /Applications/Omapeta.app
