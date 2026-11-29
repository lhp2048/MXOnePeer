#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
out="$root/../flutter/android/app/src/main/jniLibs"
stamp=$(python3 -c 'from datetime import datetime; n=datetime.now(); print("%d.%d%02d.%02d%02d" % (n.year % 100, n.month, n.day, n.hour, n.minute))')
ldflags="-s -w -X github.com/lhp2048/MXOnePeer/go/internal/appver.Stamp=${stamp}"
echo "appver ${stamp}"
build() {
  echo "build android/$1 mxonepeer-client"
  mkdir -p "$out/$2"
  CGO_ENABLED=0 GOOS=android GOARCH="$1" GOPROXY="${GOPROXY:-https://goproxy.cn,direct}" \
    go build -trimpath -ldflags "$ldflags" -o "$out/$2/libmxonepeer.so" ./cmd/mxonepeer-client
}
build arm64 arm64-v8a
