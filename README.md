# SFA 1.14.10 定制版

分支 `icmp-recverr-1.14.10-go127` 对应 [sing-box v1.14.10](https://github.com/SagerNet/sing-box/releases/tag/v1.14.10) 固定的 [Android 提交 dccb1e2](https://github.com/SagerNet/sing-box-for-android/commit/dccb1e2af2421180e27ed0b2762055137e24314a)。使用 Go 1.27.5 和独立签名。本分支为非官方构建。

## Direct 出站目标地址过滤

`patches/sing-box` 保留连接跟踪中的 UDP 批量收发能力，并为直连出站添加可选的 `reject`。例如：

```json
{
  "type": "direct",
  "tag": "direct",
  "reject": {
    "ip_is_private": true,
    "ip_cidr": ["100.64.0.0/10"]
  }
}
```

仅对配置此项的出站生效。拨号前检查候选 IP，复用已有 DNS 结果。任一条件命中就拒绝该地址，仍可尝试其他候选地址。UDP 批量发送时，连续相同 IP 在同一批内复用检查结果。此示例也会阻止正常内网访问，不会自动识别本机持有的公网地址。

## TLS 签名算法

本分支使用 Go 1.27.5 构建 libbox。准备脚本保留 `multipathtcp=0`，将上游构建参数中的 `tlssha1=1` 改为 `tlssha1=0`。普通 Go TLS 客户端因此使用包含 ML-DSA 的签名列表，不再声明两种 SHA-1 握手签名。只支持 SHA-1 握手签名的旧服务可能无法连接。使用自定义 TLS 指纹的连接需单独验证。

## ARM64 CPU 检测

本分支回移了仍在审查的 [Go CL 852165 第 2 版](https://go-review.googlesource.com/c/go/+/852165/2)（`57fd4cc18be02f65cc5c25391fa66d93d3128318`）。它尚未获得 Go 上游合并批准。[Go #82395](https://github.com/golang/go/issues/82395) 记录了 Android 加载动态库时无法读取辅助向量的情况。

- `toolchain/go-852165.patch` 保留上游增删行，只适配 Go 1.27.5 的 C 文件上下文。构建使用仓库中的固定副本。正常读取路径保持不变。无法打开 `/proc/self/auxv` 时，运行时尝试通过 Bionic 的 `getauxval` 读取系统信息。不会更改进程的转储权限或强制开启 CPU 指令。
- `toolchain/sfa_cpu.go` 和 `toolchain/cpu-log.patch` 是本分支的诊断改动。ARM64 设备启用 info 级别日志后，启动或重载服务，在日志里搜索 `SFA CPU arm64`。例如 `SFA CPU arm64: AES=true PMULL=true Go=go1.27.5` 表示当前 Go 进程识别了这两项能力。它不能证明某个具体连接使用了哪种加密套件，也不能预测延迟。
- 如需对照，在全新源码和同版工具链上设置 `STOCK_RUNTIME=true` 再运行下方准备步骤。这样会保留诊断输出和其他定制补丁，跳过 CL 852165。可分别比较同设备、同配置下的启动日志。

分支保留了 `patches/sing-tun` 的 ICMP 错误回传和 `patches/sing` 的接口名绑定兼容改动，以及下面的 DNS 和备份改动。

## 为什么 fork

### 让内网域名优先由内网 DNS 解析

SFA 的 `local` DNS 服务器（`LocalResolver`）通过 Android 的 `DnsResolver.rawQuery` / `query` 把查询交给系统解析器，并且一直带着 `DnsResolver.FLAG_NO_RETRY`。

在 AOSP 的 DnsResolver 里（`res_send.cpp`），带 `ANDROID_RESOLV_NO_RETRY` 且可用上游多于 1 个时，**不是按顺序问第一个服务器，而是按查询 ID 取模随机选一个**，并且只发一次。

HyperOS / MIUI 会在 `system_server` 里（`miui-connectivity-service.jar` 的 `ConnectivityServiceImpl.addDnsIfRequired`）给非 VPN 网络追加 DNS：只要网络下发的 DNS 不超过 2 个，就追加 `114.114.114.114`（有 IPv6 DNS 时还追加 `240c::6666`）。而且 `libnetd_resolv.so` 的 `isTrustMIUIAddDns` 会保证这两个地址不会因为统计差被跳过。

结果是：在校园网这类依赖内网 DNS 的 Wi‑Fi 上，上游列表变成 `[内网 DNS, 114.114.114.114]`，SFA 约一半的查询会落到 114 上，内网域名被解析成公网地址，并写进该网络的系统 DNS 缓存。

实测（Wi‑Fi 上游为 `[172.18.0.11, 114.114.114.114]`，同一内网域名，查询 20 次）：

| 标志 | 来自内网 DNS | 来自 114 |
|---|---|---|
| 不带 NO_RETRY | 20 | 0 |
| 带 NO_RETRY | 9 | 11 |

去掉 `FLAG_NO_RETRY` 后，系统解析器恢复默认行为：按列表顺序询问，只有前面的服务器失败或超时才轮到后面的 114。

### 避免系统备份中断 VPN

在 Android 16 上，Google 自动备份可能让 SFA 进入受限备份模式，备份结束时系统会终止应用进程，正在使用的 VPN 也随之断开。本分支让备份在正常应用进程中执行，保留原有备份内容，避免因备份中断连接。

### 让 traceroute 和 mtr 能看到中间跳

Android 上普通应用通常只能使用非特权 ICMP 套接字。即使 ping 得通，使用 ICMP 的 traceroute 和 mtr 也可能收不到中间路由器返回的超时消息。本分支在直连转发时保留客户端设置的 TTL，并从内核错误队列取回超时和目标不可达消息，转交给客户端。

### 让 WireGuard 能绑定本机回环接口

有时只想让手机上的其他应用连接 WireGuard 端点，但 Android 提供的网络接口列表可能不包含回环接口 `lo`。此时设置 `bind_interface` 为 `lo` 会导致端点启动失败。本分支在列表中找不到接口时，改用 `SO_BINDTODEVICE` 让内核按名称绑定，既能保留仅限本机访问的设置，也能在接口确实不存在时报告错误。

### 让 Go 正确识别 ARM64 硬件加速能力

部分 Android 应用进程无法读取 `/proc/self/auxv`。即使手机支持 AES 和 PMULL，Go 加载 `libbox.so` 时也可能漏掉这两项能力，导致 AES-GCM 使用软件实现。本分支回移了仍在审查的 Go 补丁，读取失败时通过系统接口 `getauxval` 获取 CPU 能力，并在启动日志中显示 Go 的实际检测结果。

## 改动

### 1. 去掉 NO_RETRY

`app/src/main/java/io/nekohasekai/sfa/bg/LocalResolver.kt` 中三次 `DnsResolver` 调用的 flags，从 `DnsResolver.FLAG_NO_RETRY` 改为 `0`：

- `exchange()` 中的 `rawQuery`
- `lookup()` 中指定类型的 `query`
- `lookup()` 中不指定类型的 `query`

副作用：上游服务器不通时，系统解析器会重试并依次尝试下一个，单次查询可能变慢（受系统的超时和重试次数控制）。

### 2. 备份时不进受限模式（不再被 Google 备份杀掉）

`app/src/main/AndroidManifest.xml` 的 `<application>` 中声明：

```xml
<property
    android:name="android.app.backup.PROPERTY_USE_RESTRICTED_BACKUP_MODE"
    android:value="false" />
```

原因：Google 备份（Auto Backup）做完整备份时，系统默认以"受限模式"拉起应用，备份结束后必须杀掉进程来重置这个状态（`BackupAgentConnectionManager.unbindAgent` → `killApplicationProcess`），正在运行的 VPN 也会随之断开，记录为 `SIGNALED 9`、无 description。由 GMS 主动发起的备份不检查应用是否在前台，所以 VPN 开着也照杀。

Android 16 起应用可以通过上述属性选择不进受限模式（见 Google issue [381899617](https://issuetracker.google.com/issues/381899617)），此时备份代理直接在运行中的进程里执行，备份后不杀进程，备份照常进行。没有声明时，`targetSdk ≥ 36` 的应用由备份通道（GMS）下发的名单决定，`targetSdk < 36` 一律进受限模式。Android 15 及以下忽略该属性。

备份内容不变（仍只有 `profiles.db`、`settings.db`、`configs`）。不进受限模式时会正常加载 `Application`，`onCreate` 中没有自动启动 VPN 等副作用。

包名仍是 `io.nekohasekai.sfa`。自行签名的 APK 与官方版签名不同，需要先卸载官方版（数据会丢失，请先导出配置）。

## 编译

以下流程整理自 sing-box v1.14.10 的 `Makefile` 和 `.github/workflows/build.yml`（`build_android_library` / `build_android` 两个 job）。工作流在临时目录复制 Go 并应用补丁。

### 1. 环境

- Go `1.27.5`（`version.properties` 中的 `GO_VERSION`）
- JDK 17（CI 使用 Temurin 17）
- Android SDK（compileSdk 37）、NDK r28（`28.0.13004108`），设置 `ANDROID_NDK_HOME`

### 2. 编译 libbox.aar（在 sing-box 主仓库中）

```sh
# 在定制 SFA 仓库根目录用 Bash 运行，使用独立的临时源码目录
fork_root=$PWD
cd "$(mktemp -d)"
git clone -b v1.14.10 https://github.com/SagerNet/sing-box
cd sing-box
source "$fork_root/toolchain/prepare.sh"
make lib_install                       # 安装 sagernet/gomobile、gobind v0.1.13
export PATH="$PATH:$(go env GOPATH)/bin"
make lib_android                       # 即 go run ./cmd/internal/build_libbox -target android
# 生成 libbox.aar 与 libbox-legacy.aar
```

CI 是按架构（`-platform android/arm64` 等）分别编译，再用 `go run ./cmd/internal/merge_aar` 合并。本地直接 `make lib_android` 会一次编出全部架构。

### 3. 编译 APK（在本仓库中）

```sh
mkdir -p app/libs
cp /path/to/sing-box/libbox.aar /path/to/sing-box/libbox-legacy.aar app/libs/
./gradlew :app:assembleOtherRelease        # Android 7+，输出 app/build/outputs/apk/other/release/
./gradlew :app:assembleOtherLegacyRelease  # Android 5/6 版本
```

release 构建需要签名：把 keystore 放到 `app/release.keystore`，并在 `local.properties` 中写入
`KEYSTORE_PASS`、`ALIAS_NAME`、`ALIAS_PASS`（或把整个 properties 文件 base64 后放进环境变量 `LOCAL_PROPERTIES`，CI 就是这么做的）。
不想配置签名可以用 `./gradlew :app:assembleOtherDebug`，生成调试签名的 APK。

上游 CI 还会运行 `go run ./cmd/internal/update_android_version --ci` 根据 git 标签改写 `version.properties`；本分支已经是 `1.14.10`（versionCode 759），无需执行。

### GitHub Actions

`.github/workflows/build.yml` 移植自 sing-box v1.14.10 的 `build_android_library` / `build_android` 两个 job：
按 4 个架构并行编译 libbox，用 `merge_aar` 合并，再打包 `other`（Android 7+）和 `other-legacy`（Android 5/6）两种 APK，作为 Artifacts 上传。
推送到本分支会触发构建。若默认分支也已注册该工作流，可手动运行并勾选 `stock_runtime` 生成对照包。对照包不走发布步骤。
手动运行时勾选 `publish`，会把 release 签名的 APK 发布到标签 `1.14.10-icmp-go127` 的 GitHub Release（已存在则删除后重建）。

签名通过仓库 secrets 配置：

- `KEYSTORE`：`base64 -w0 release.keystore` 的结果
- `LOCAL_PROPERTIES`：内容为下面三行的文件再 base64 一次

```properties
KEYSTORE_PASS=...
ALIAS_NAME=...
ALIAS_PASS=...
```

两个 secret 都配置时编译 release；否则退回 debug 版本，此时每次运行都用新生成的调试签名，不能覆盖安装上一次的 APK。

---

# SFA

Experimental Android client for sing-box, the universal proxy platform.

## Documentation

https://sing-box.sagernet.org/installation/clients/sfa/

## License

```
Copyright (C) 2022 by nekohasekai <contact-sagernet@sekai.icu>

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program. If not, see <http://www.gnu.org/licenses/>.

In addition, no derivative work may use the name or imply association
with this application without prior consent.
```

Under the license, that forks of the app are not allowed to be listed on F-Droid or other app stores
under the original name.
