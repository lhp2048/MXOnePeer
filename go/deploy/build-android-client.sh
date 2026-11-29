#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
out="$root/../flutter/android/app/src/main/jniLibs"
build() {
  echo "build android/$1 mxonepeer-client"
  mkdir -p "$out/$2"
  CGO_ENABLED=0 GOOS=android GOARCH="$1" GOPROXY="${GOPROXY:-https://goproxy.cn,direct}" \
    go build -trimpath -ldflags "-s -w" -o "$out/$2/libmxonepeer.so" ./cmd/mxonepeer-client
}
build arm64 arm64-v8a
