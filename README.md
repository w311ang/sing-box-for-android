# SFA 1.14.10 定制客户端

本分支只维护 Android 客户端和版本信息。核心、工具链和编译流程见 [sing-box 定制分支](https://github.com/w311ang/sing-box/tree/sfa-1.14.10)。请从核心仓库检出其固定的 `clients/android` 子模块。签名构建由本仓库的 `ci-sfa-1.14.10` 分支调用核心工作流。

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
