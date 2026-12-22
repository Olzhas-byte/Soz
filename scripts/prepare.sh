#!/usr/bin/env bash
# Runs on the macOS runner before the project is generated. Fetches the pinned
# engines into Vendor/: transcribe.cpp (speech) and llama.cpp (tasks).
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

fetch_llama() {
  local version="b13633"
  local checksum="88cf3687bc1d3921b97c9a758245f0a2c927f907d611d50da257106e8b2e8d3e"
  [ -d Vendor/llama.xcframework ] && return 0

  local work
  work="$(mktemp -d)"
  curl -sSfL -o "$work/llama.zip" \
    "https://github.com/ggml-org/llama.cpp/releases/download/$version/llama-$version-xcframework.zip"
  echo "$checksum  $work/llama.zip" | shasum -a 256 -c -
  unzip -q "$work/llama.zip" -d "$work"
  mv "$(find "$work" -type d -name llama.xcframework | head -1)" Vendor/llama.xcframework
  echo "llama.cpp $version is ready."
}

fetch_transcribe
fetch_llama
