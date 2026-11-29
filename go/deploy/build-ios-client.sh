#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
out="${1:-$root/../flutter/ios/Runner/Engine}"
mkdir -p "$out"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
clang=$(xcrun --sdk iphoneos --find clang)
export CGO_ENABLED=1
export GOOS=ios
export GOARCH=arm64
export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
export CC="$clang"
export CGO_CFLAGS="-isysroot $sdk -arch arm64 -miphoneos-version-min=15.0"
export CGO_LDFLAGS="-isysroot $sdk -arch arm64 -miphoneos-version-min=15.0"
cd "$root"
echo "build ios/arm64 mxonepeer-client"
go build -buildmode=c-archive -trimpath -o "$out/libmxonepeer.a" ./cmd/mxonepeer-client
