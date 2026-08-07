# libghostty-vt prebuilt

这个仓库为 C/CGO 使用者构建并发布 Ghostty 的 `libghostty-vt`。使用预编译包时不需要安装 Zig，也不需要下载 Ghostty 源码。

默认版本锁定在 [`config/versions.env`](config/versions.env)：

```text
ZIG_VERSION=0.15.2
GHOSTTY_COMMIT=d4ac93a0395d321b043ee0116dc8a1a384f0fb83
```

## 支持的包

| 包 | Zig target | 兼容基线 |
|---|---|---|
| `darwin-arm64` | `aarch64-macos.12.0` | macOS 12 |
| `linux-amd64-glibc` | `x86_64-linux-gnu.2.17` | glibc 2.17 / CentOS 7 |
| `linux-arm64-glibc` | `aarch64-linux-gnu.2.17` | glibc 2.17 / CentOS 7 |
| `linux-amd64-musl` | `x86_64-linux-musl` | musl |
| `linux-arm64-musl` | `aarch64-linux-musl` | musl |

所有库使用 `ReleaseFast`、`-Dcpu=baseline` 和 SIMD 构建。每个平台提供静态库、动态库、C 头文件、可迁移 pkg-config 文件、构建元数据及完整的相关许可证。Release 另附独立符号包和 `SHA256SUMS`。

上游在 macOS 宿主构建时默认采用 macOS 13；本仓库在精确 commit 上应用 [`patches/ghostty-preserve-macos-deployment-target.patch`](patches/ghostty-preserve-macos-deployment-target.patch)，只保留调用方显式传入的 macOS 12 deployment target。最终产物会再用 `otool` 验证。

## 本地构建

基础依赖为 Bash、Git、curl、jq、Make、tar 和 xz。脚本会自动下载并校验指定版本的 Zig，并检出、验证指定 Ghostty 完整 commit。

```bash
make print-config
make list-targets
make build TARGET=linux-amd64-glibc
make build-all
make package TARGET=linux-amd64-glibc
make test TARGET=linux-amd64-glibc
```

Linux amd64 可以交叉编译全部五个目标。为 Linux arm64 主包拆分符号时还需要 `aarch64-linux-gnu-objcopy`；Darwin 最终符号包由 macOS Actions runner 生成。设置 `STRIP_MODE=require` 可以在缺少对应符号工具时直接失败。

完整 Linux 运行测试使用 Docker：

```bash
make test-full TARGET=linux-amd64-glibc
make test-full TARGET=linux-amd64-musl
```

在 amd64 主机测试 arm64 包需要先配置 QEMU binfmt。glibc 包会在 manylinux2014（glibc 2.17）环境运行；musl 包会在 Alpine 环境运行。

构建缓存位于 `.cache/`，中间产物位于 `build/`，Release Assets 位于 `dist/`。`make clean` 只删除 `build/` 和 `dist/`，保留下载缓存。

临时覆盖默认版本时，必须提供 Ghostty 的完整 40 位 SHA：

```bash
ZIG_VERSION=0.15.2 \
GHOSTTY_COMMIT=d4ac93a0395d321b043ee0116dc8a1a384f0fb83 \
make package TARGET=linux-amd64-glibc
```

## 在 koko / Go CGO 中使用

解压对应平台的主包，然后指定其中的 pkg-config 目录：

```bash
export LIBGHOSTTY_VT_ROOT=/path/to/libghostty-vt
export PKG_CONFIG_PATH="${LIBGHOSTTY_VT_ROOT}/lib/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"

pkg-config --cflags --libs libghostty-vt
pkg-config --cflags --libs libghostty-vt-static
```

动态链接的 CGO 文件可以直接声明：

```go
/*
#cgo pkg-config: libghostty-vt
#include <ghostty/vt.h>
*/
import "C"
```

静态链接时将模块名换成 `libghostty-vt-static`。运行动态链接程序时，需要把包内 `lib/` 加入 Linux 的 `LD_LIBRARY_PATH`、macOS 的 `DYLD_LIBRARY_PATH`，或者在最终程序中配置合适的 rpath。

## CI 与 Release

[`ci.yml`](.github/workflows/ci.yml) 会在 push 和 pull request 上并行构建、打包并运行五个平台的验证。Linux 使用各自基线容器，Darwin 在 Apple Silicon `macos-14` runner 上检查 macOS 12 deployment target 并运行 C/CGO 测试。

[`release.yml`](.github/workflows/release.yml) 支持两种方式：

1. 推送与固定配置严格匹配的标签：

   ```bash
   make print-config
   git tag ghostty-d4ac93a0395d-zig-0.15.2
   git push origin ghostty-d4ac93a0395d-zig-0.15.2
   ```

2. 在 GitHub Actions 中手动运行 `Release`，可留空并读取固定配置，也可输入其他 Zig 版本和 Ghostty 完整 SHA。

Release 标签格式为 `ghostty-<12位Ghostty SHA>-zig-<Zig版本>`。如果 Release 已存在，工作流更新说明并使用 `--clobber` 覆盖同名 Assets。

> Ghostty 的 libghostty C API 仍可能发生不兼容变化，因此每个包都绑定到精确 commit。
