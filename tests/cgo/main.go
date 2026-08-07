package main

/*
#include <ghostty/vt.h>
*/
import "C"

import (
	"fmt"
	"os"
	"unsafe"
)

func main() {
	var simd C.bool
	var optimize C.GhosttyOptimizeMode
	var version C.GhosttyString

	if C.ghostty_build_info(C.GHOSTTY_BUILD_INFO_SIMD, unsafe.Pointer(&simd)) != C.GHOSTTY_SUCCESS ||
		C.ghostty_build_info(C.GHOSTTY_BUILD_INFO_OPTIMIZE, unsafe.Pointer(&optimize)) != C.GHOSTTY_SUCCESS ||
		C.ghostty_build_info(C.GHOSTTY_BUILD_INFO_VERSION_STRING, unsafe.Pointer(&version)) != C.GHOSTTY_SUCCESS {
		fmt.Fprintln(os.Stderr, "ghostty_build_info failed")
		os.Exit(10)
	}
	if !bool(simd) || optimize != C.GHOSTTY_OPTIMIZE_RELEASE_FAST || version.ptr == nil || version.len == 0 {
		fmt.Fprintln(os.Stderr, "unexpected libghostty-vt build configuration")
		os.Exit(11)
	}

	value := C.GoStringN((*C.char)(unsafe.Pointer(version.ptr)), C.int(version.len))
	fmt.Printf("libghostty-vt %s (CGO, SIMD=yes, optimize=ReleaseFast)\n", value)
}
