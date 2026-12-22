#!/usr/bin/env bash
# Runs on the macOS runner before the project is generated. Fetches the pinned
# engines into Vendor/: transcribe.cpp (speech) and llama.cpp (tasks).
# With the argument "simulator" llama.cpp also gets its simulator part, which the
# release archive lacks and which takes a few minutes to compile.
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

add_llama_simulator() {
  # The commit of the release b13633.
  local commit="e251ff1fd3fb062bd2c7dda9d0c228039f1b06b8"
  [ -d Vendor/llama.xcframework/ios-arm64-simulator ] && return 0

  command -v cmake >/dev/null || brew install cmake
  local work vendor
  work="$(mktemp -d)"
  vendor="$PWD/Vendor"
  git -C "$work" init --quiet
  git -C "$work" fetch --quiet --depth 1 https://github.com/ggml-org/llama.cpp.git "$commit"
  git -C "$work" checkout --quiet FETCH_HEAD
  # The runners are Apple silicon; the Intel half would only take time.
  sed -i '' 's/"arm64;x86_64"/"arm64"/' "$work/build-xcframework.sh"
  (cd "$work" && ./build-xcframework.sh ios-sim) > "$work/build.log" 2>&1 || { tail -60 "$work/build.log"; exit 1; }
  xcodebuild -create-xcframework \
    -framework "$vendor/llama.xcframework/ios-arm64/llama.framework" \
    -framework "$work/build-ios-sim/framework/llama.framework" \
    -output "$work/llama.xcframework"
  rm -rf "$vendor/llama.xcframework"
  mv "$work/llama.xcframework" "$vendor/llama.xcframework"
  echo "llama.cpp for the simulator is ready."
}

fetch_transcribe
fetch_llama
if [ "${1:-}" = simulator ]; then
  add_llama_simulator
fi
