#!/usr/bin/env bash
# Runs on the macOS runner before the project is generated. Fetches the pinned
# transcribe.cpp Swift binding and its prebuilt Apple framework into Vendor/.
set -euo pipefail
cd "$(dirname "$0")/.."

version="v0.6.0"
checksum="f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
target="Vendor/transcribe.cpp"

if [ -d "$target/bindings/swift/build-apple/TranscribeCpp.xcframework" ]; then
  exit 0
fi

rm -rf "$target"
mkdir -p Vendor
git clone --quiet --depth 1 --branch "$version" --filter=blob:none --sparse \
  https://github.com/handy-computer/transcribe.cpp.git "$target"
git -C "$target" sparse-checkout set bindings/swift

archive="$(mktemp -d)/TranscribeCpp.xcframework.zip"
curl -sSL -o "$archive" \
  "https://github.com/handy-computer/transcribe.cpp/releases/download/$version/TranscribeCpp.xcframework.zip"
echo "$checksum  $archive" | shasum -a 256 -c -
mkdir -p "$target/bindings/swift/build-apple"
unzip -q "$archive" -d "$target/bindings/swift/build-apple"
echo "transcribe.cpp $version is ready."
