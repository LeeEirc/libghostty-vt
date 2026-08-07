#include <ghostty/vt.h>

#include <stdbool.h>
#include <stdio.h>

int main(void) {
    bool simd = false;
    GhosttyOptimizeMode optimize = GHOSTTY_OPTIMIZE_DEBUG;
    GhosttyString version = {0};

    if (ghostty_build_info(GHOSTTY_BUILD_INFO_SIMD, &simd) != GHOSTTY_SUCCESS) {
        return 10;
    }
    if (ghostty_build_info(GHOSTTY_BUILD_INFO_OPTIMIZE, &optimize) != GHOSTTY_SUCCESS) {
        return 11;
    }
    if (ghostty_build_info(GHOSTTY_BUILD_INFO_VERSION_STRING, &version) != GHOSTTY_SUCCESS) {
        return 12;
    }
    if (!simd || optimize != GHOSTTY_OPTIMIZE_RELEASE_FAST || version.ptr == NULL || version.len == 0) {
        return 13;
    }

    printf("libghostty-vt %.*s (SIMD=yes, optimize=ReleaseFast)\n",
           (int)version.len, (const char *)version.ptr);
    return 0;
}

