#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p dist
stamp=$(python3 -c 'from datetime import datetime; n=datetime.now(); print("%d.%d%02d.%02d%02d" % (n.year % 100, n.month, n.day, n.hour, n.minute))')
ldflags="-s -w -X github.com/lhp2048/MXOnePeer/go/internal/appver.Stamp=${stamp}"
echo "appver ${stamp}"
build() {
  echo "build $1/$2 $4"
  CGO_ENABLED=0 GOOS="$1" GOARCH="$2" go build -trimpath -ldflags "$ldflags" -o "dist/$4-$1-$2$3" "./cmd/$4"
}
build darwin amd64 "" mxonepeer
build darwin arm64 "" mxonepeer
build linux amd64 "" mxonepeer
build windows amd64 ".exe" mxonepeer
build darwin amd64 "" mxonepeer-client
build darwin arm64 "" mxonepeer-client
