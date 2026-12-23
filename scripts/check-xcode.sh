#!/usr/bin/env bash
set -euo pipefail
xcodebuild -version
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
[[ "${sdk%%.*}" -ge 27 ]] || { echo "::error::iOS SDK 27 of nieuwer ontbreekt, gevonden: $sdk"; exit 1; }
