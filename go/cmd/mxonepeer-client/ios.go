//go:build ios

package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"sync"
)

var iosStart sync.Once

//export MxonepeerStart
func MxonepeerStart(stateDirC *C.char, hostnameC *C.char) {
	stateDir := C.GoString(stateDirC)
	hostname := C.GoString(hostnameC)
	iosStart.Do(func() {
		go func() {
			_ = runClient(context.Background(), stateDir, hostname, "mxonepeer-ios", "127.0.0.1", 19020, 18020)
		}()
	})
}
