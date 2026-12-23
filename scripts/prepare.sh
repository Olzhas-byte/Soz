#!/usr/bin/env bash
# Runs on the macOS runner before the project is generated. Fetches the pinned
# speech engine transcribe.cpp into Vendor/.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Vendor

fetch_transcribe() {
  local version="v0.6.0"
  local checksum="f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
  local target="Vendor/transcribe.cpp"
  [ -d "$target/bindings/swift/build-apple/TranscribeCpp.xcframework" ] && return 0

  rm -rf "$target"
  git clone --quiet --depth 1 --branch "$version" --filter=blob:none --sparse \
    https://github.com/handy-computer/transcribe.cpp.git "$target"
  git -C "$target" sparse-checkout set bindings/swift

  local archive
  archive="$(mktemp -d)/TranscribeCpp.xcframework.zip"
  curl -sSfL -o "$archive" \
    "https://github.com/handy-computer/transcribe.cpp/releases/download/$version/TranscribeCpp.xcframework.zip"
  echo "$checksum  $archive" | shasum -a 256 -c -
  mkdir -p "$target/bindings/swift/build-apple"
  unzip -q "$archive" -d "$target/bindings/swift/build-apple"
  echo "transcribe.cpp $version is ready."
}

fetch_transcribe
