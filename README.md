# claude-env-check · Claude 环境自检

> 一条命令检查你的网络环境是否适合使用 Claude：**住宅 IP / 时区一致 / DNS 泄露 / IPv6 泄露 / 延迟抖动 / 地区支持**。
> Shell 与 PowerShell 双平台，单文件零依赖，只读取信息，不修改系统、不上传任何数据。

```
  ╔════════════════════════════════════════════╗
  ║    Claude Env Check v3  ·  by Xiaoyu       ║
  ╚════════════════════════════════════════════╝
```

---

## ✨ 检测项（11 项 · 160 分制）

| # | 检测项 | 说明 |
|---|---|---|
| 1 | **出口 IP 与归属** | IP、国家/城市、运营商、ASN，多数据源自动回退 |
| 2 | **IP 质量** | 按 ASN 判定住宅 / 机房，识别代理与 VPN 标记 |
| 3 | **时区与时间** | IP 时区 vs 系统时区是否一致，系统时间偏差（NTP 校验） |
| 4 | **系统语言** | 是否为英文环境 |
| 5 | **IPv6 泄露** | 有 IPv6 出口时判断是否与 IPv4 同源，避免真实地址暴露 |
| 6 | **IP 稳定性** | 3 次采样，判断是静态还是动态 IP |
| 7 | **延迟与抖动** | 5 次采样算平均 / 最小 / 最大 / 抖动 |
| 8 | **服务连通性** | claude.ai / api.anthropic.com / anthropic.com 三域名实测 |
| 9 | **地区支持** | 当前 IP 国家是否在 Anthropic 开放地区内 |
| 10 | **浏览器侧提示** | WebRTC / Secure DNS / UA 的手动核对清单 |
| 11 | **DNS 出口** | 解析器出口 IP 归属，检测 DNS 泄露与 EDNS 网段暴露 |

## 🚀 快速开始

### macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/JunWan666/claude-env-check/main/claude-check.sh | bash
```

可选参数：

```bash
# 快速模式：跳过 IP 采样与延迟测试，约 3 秒出结果
curl -fsSL https://raw.githubusercontent.com/JunWan666/claude-env-check/main/claude-check.sh | bash -s -- --quick

# JSON 输出：便于记录与对比历史
curl -fsSL https://raw.githubusercontent.com/JunWan666/claude-env-check/main/claude-check.sh | bash -s -- --json
```

### Windows（PowerShell 5.1+）

```powershell
irm https://raw.githubusercontent.com/JunWan666/claude-env-check/main/claude-check.ps1 | iex
```

> Windows 版走系统自带 `curl.exe`（Win10 1803+）计时，与 macOS 口径一致；没有 `curl.exe` 时自动回退 `Invoke-WebRequest` 并预热一次。

### 本地运行

```bash
git clone https://github.com/JunWan666/claude-env-check.git
cd claude-env-check
bash claude-check.sh            # macOS / Linux
pwsh ./claude-check.ps1         # Windows / PowerShell
```

## 📊 输出示例

```
[1] 出口 IP 与归属
  IP          203.0.113.45
  位置        US United States / New York / New York
  运营商      Example ISP
  ASN         AS7922 Example Cable, LLC

[2] IP 质量判定
  ✅ 住宅 / 家宽 IP（Example ISP）
  ✅ 未被识别为 代理 / VPN

[3] 时区与时间
  IP 时区     America/New_York
  系统时区    America/New_York (UTC-0500)
  ✅ 时区一致
  时间偏差    0 秒
  ✅ 系统时间准确（偏差 0s）

[5] IPv6 泄露检测
  ✅ 无 IPv6 出口（不会泄露）

[7] Claude 延迟与抖动
  平均 749ms  最小 685ms  最大 985ms  抖动 300ms
  ⚠️  抖动偏大（300ms）

[11] DNS 出口检测
  系统 DNS    192.0.2.1
  解析器出口  203.0.113.53
  解析器归属  US  AS13335 Cloudflare, Inc.
  ✅ DNS 解析器与业务 IP 同国（US）

════════════ 总分 ════════════
  150 / 160  (93%)  优秀 — 环境干净
```

## 🎯 评分体系

| 项目 | 分值 | 判定 |
|---|---|---|
| 住宅 / 家宽 IP | 25 | 按 ASN 与运营商名判断，机房 IP 直接 0 分 |
| 未被识别为代理 | 25 | 数据源未返回时按通过（无证据 ≠ 有问题）|
| 时区一致 | 20 | IP 时区须与系统时区一致 |
| 服务全部可达 | 20 | 三个域名均连通（403/404 属正常的 CF 拦截）|
| 系统时间准确 | 10 | 与 HTTP Date 偏差 ≤ 120 秒 |
| IPv6 无泄露 | 10 | 无 IPv6 出口，或与 IPv4 同国同源 |
| IP 静态 | 10 | 3 次采样 IP 一致 |
| 延迟稳定 | 10 | 抖动 ≤ 150ms 满分，≤ 400ms 警告 |
| 地区受支持 | 10 | 不在 Anthropic 限制地区 |
| DNS 出口干净 | 10 | 解析器不在中国大陆，且与业务 IP 同国 |

> 满分 160。**≥85% 优秀，≥60% 一般，<60% 较差。**

## 🔍 几个设计说明

**为什么「查不到」不扣分？**

代理环境下系统 DNS（常见是 `10.0.0.1` 这类路由器地址）往往不可达，`dig` 超时是正常现象，不是 DNS 泄露。脚本把它判为「无法判定，不计分」，而不是报错扣分。

**DNS 出口为什么永远不等于你的 IP？**

「DNS 出口」指的是**替你递归解析的那台服务器的 IP**，不是你的出口 IP。你的代理只是通道，回答问题的是解析器（Cloudflare / Google 等）。要判断的是**解析器归属国与业务 IP 是否一致**——不一致才可疑。

**IPv6 检测为什么要校验格式？**

部分回显服务（如 `api64.ipify.org`）在没有 IPv6 时会回退返回 IPv4，直接拿结果判断会误报「IPv6 与 IPv4 不一致」。脚本改用纯 IPv6 端点并校验地址含 `:`，否则视为无 IPv6。

## ❓ 常见问题

**Q：延迟抖动很大怎么办？**

先看代理线路是否在故障期（供应商 status 页）。移动网络对 UDP 有 QoS，换成 TCP 节点（如 trojan）通常能降 40~80ms 抖动。

**Q：macOS 上时间偏差显示 -18000 秒？**

老版本 bug（`date -j -f` 默认按本地时区解析 GMT 字符串），v3 已修：改用 `TZ=UTC` 解析，并加了「差值超过 1 天则判为解析异常」的保护。

**Q：Windows 上中文变成「服服务务」这种叠字？**

PowerShell 5.1 的 ConHost 在连续 `-NoNewline` 写入时会重复绘制双字节字符。v3 已改为每行只调用一次 `Write-Host`。

**Q：脚本会修改我的系统吗？**

不会。只做网络查询和读取系统配置（时区、语言、DNS、IPv6），不写任何文件、不装任何东西、不上传数据。

## 📄 License

[MIT](LICENSE) © 2026 JunWan666

---

<sub>README 中的 IP 均为 RFC 5737 文档保留示例段（192.0.2.0/24、198.51.100.0/24、203.0.113.0/24），非真实地址。</sub>
