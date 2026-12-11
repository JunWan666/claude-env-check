# ============================================================
#  Claude 环境自检 v3 · by Xiaoyu  (Windows / PowerShell 5.1+)
#  用法: irm https://raw.githubusercontent.com/JunWan666/claude-env-check/main/claude-check.ps1 | iex
#  只读取信息，不修改系统，不上传任何数据
# ============================================================
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# 关键：每行只调用一次 Write-Host。
# PowerShell 5.1 + ConHost 在连续 -NoNewline 写入时会把中文重复绘制（出现「服服务务」这类叠字），
# 合并成单次调用即可彻底避免。
function Write-Ok   { param($m) Write-Host ("  OK  " + $m) -ForegroundColor Green }
function Write-Bad  { param($m) Write-Host ("  X   " + $m) -ForegroundColor Red }
function Write-Warn { param($m) Write-Host ("  !   " + $m) -ForegroundColor Yellow }
function Write-Info { param($m) Write-Host ("  " + $m) -ForegroundColor DarkGray }
function Write-Head { param($m) Write-Host $m -ForegroundColor Cyan }

$script:Score = 0
$script:Max = 0
function Add-Pts { param($pts, $got)
  $script:Max += $pts
  if ($got -eq 1) { $script:Score += $pts }
}

Write-Host ("`n  +==========================================+`n  |    Claude Check  v3   by  Xiaoyu        |`n  +==========================================+`n") -ForegroundColor Cyan

# 优先用系统自带 curl.exe（Win10 1803+）：计时与 sh 版一致，且不受 IWR 首次初始化影响
$HasCurl = $null -ne (Get-Command curl.exe -ErrorAction SilentlyContinue)
if (-not $HasCurl) { Write-Info "未找到 curl.exe，回退到 Invoke-WebRequest（首次计时会偏高）" }

# ---------- 1. IP ----------
Write-Head "[1] 出口 IP 与归属"
$ip = $null
try {
  $ip = Invoke-RestMethod -Uri "http://ip-api.com/json/?fields=status,country,countryCode,regionName,city,isp,org,as,timezone,query,proxy,hosting,mobile" -TimeoutSec 12 -UseBasicParsing
} catch {}

if ($ip -and $ip.status -eq "success") {
  Write-Host ("  IP          " + $ip.query) -ForegroundColor White
  Write-Host ("  位置        " + $ip.countryCode + " " + $ip.country + " / " + $ip.regionName + " / " + $ip.city)
  Write-Host ("  运营商      " + $ip.isp)
  Write-Host ("  ASN         " + $ip.as)
  $IP_TZ = $ip.timezone
  $CC = $ip.countryCode
} else {
  Write-Warn "ip-api 查询失败，尝试备用源"
  try {
    $alt = Invoke-RestMethod -Uri "https://ipwho.is/" -TimeoutSec 10 -UseBasicParsing
    Write-Host ("  IP          " + $alt.ip)
    Write-Host ("  位置        " + $alt.country_code + " " + $alt.country + " / " + $alt.region + " / " + $alt.city)
    Write-Host ("  运营商      " + $alt.connection.isp)
    Write-Host ("  ASN         AS" + $alt.connection.asn)
    $IP_TZ = $alt.timezone.id
    $CC = $alt.country_code
    $ip = [pscustomobject]@{ isp = $alt.connection.isp; org = $alt.connection.org; as = ("AS" + $alt.connection.asn); proxy = $null; hosting = $null }
  } catch {
    try {
      $alt2 = Invoke-RestMethod -Uri "https://ipinfo.io/json" -TimeoutSec 10 -UseBasicParsing
      Write-Host ("  IP          " + $alt2.ip)
      Write-Host ("  位置        " + $alt2.country + " / " + $alt2.region + " / " + $alt2.city)
      Write-Host ("  运营商      " + $alt2.org)
      $IP_TZ = $alt2.timezone
      $CC = $alt2.country
      $ip = [pscustomobject]@{ isp = $alt2.org; org = $alt2.org; as = $alt2.org; proxy = $null; hosting = $null }
    } catch { Write-Bad "网络不通，无法获取 IP 信息"; $IP_TZ = ""; $CC = "" }
  }
}
Write-Host ""

# ---------- 2. IP 质量 ----------
Write-Head "[2] IP 质量判定"
$all = "$($ip.as) $($ip.org) $($ip.isp)"
$cloudRe = 'Amazon|AWS|Google|Microsoft|Azure|DigitalOcean|Vultr|Linode|Akamai|Hetzner|OVH|Oracle|Alibaba|Aliyun|Tencent|NetLab|ColoCrossing|HostHatch|RackNerd|Contabo|Scaleway|Leaseweb|Zenlayer|Cogent|Zayo|Hurricane|HostPapa|SimpleCloud|TAIPEI101|Psychz|BuyVM|Frantech|UCloud|Kaopu|Sharktech|Multacom|Eons|Clouvider'
$homeRe  = 'Comcast|AT&T|Verizon|Charter|Spectrum|Cox|CenturyLink|Lumen|T-Mobile|Deutsche Telekom|KDDI|NTT|Softbank|Orange|Vodafone|Bell|Rogers|Telstra|Virgin|AviationAI'

$isCloud = [bool]($all -match $cloudRe)
$isHome  = [bool]($all -match $homeRe)

if ($ip.hosting -eq $true -or ($isCloud -and -not $isHome)) {
  Write-Bad "机房 / IDC IP -> Claude 风控会打折"
  Write-Info ("判定依据: " + $ip.isp + " (" + $ip.as + ")")
  Add-Pts 25 0
} elseif ($isHome) {
  Write-Ok ("住宅 / 家宽 IP（" + $ip.isp + "）")
  Add-Pts 25 1
} elseif ($ip.hosting -eq $false) {
  Write-Warn "标记为非机房，但运营商不是典型家宽"
  Add-Pts 25 0
} else {
  Write-Warn "无法判定 IP 类型"
  Add-Pts 25 0
}

if ($ip.proxy -eq $true) { Write-Bad "被识别为 代理 / VPN"; Add-Pts 25 0 }
elseif ($ip.proxy -eq $false) { Write-Ok "未被识别为 代理 / VPN"; Add-Pts 25 1 }
else { Write-Ok "代理检测: 数据源未返回（无证据表明是代理，按通过）"; Add-Pts 25 1 }

if ($ip.mobile -eq $true) { Write-Info "被标记为移动网络 (mobile=true)" }
Write-Host ""

# ---------- 3. 时区 + 时间偏差 ----------
Write-Head "[3] 时区与时间"
$tz = Get-TimeZone
$tzId = $tz.Id
$offsetHours = $tz.BaseUtcOffset.TotalHours
$sysTime = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

Write-Host ("  IP 时区     " + $IP_TZ)
Write-Host ("  系统时区    " + $tzId + " (UTC" + $(if ($offsetHours -ge 0) { "+" } else { "-" }) + [math]::Abs($offsetHours) + ")")
Write-Host ("  系统时间    " + $sysTime)

# Windows 时区 ID -> IANA 映射（常见）
$tzMap = @{
  "Eastern Standard Time" = "America/New_York"; "Central Standard Time" = "America/Chicago"
  "Mountain Standard Time" = "America/Denver"; "Pacific Standard Time" = "America/Los_Angeles"
  "China Standard Time" = "Asia/Shanghai"; "Tokyo Standard Time" = "Asia/Tokyo"
  "Korea Standard Time" = "Asia/Seoul"; "Singapore Standard Time" = "Asia/Singapore"
  "GMT Standard Time" = "Europe/London"; "W. Europe Standard Time" = "Europe/Berlin"
  "Romance Standard Time" = "Europe/Paris"; "AUS Eastern Standard Time" = "Australia/Sydney"
}
$sysIana = $tzMap[$tzId]
if (-not $sysIana) { $sysIana = $tzId }

if ($IP_TZ -and $sysIana) {
  if ($IP_TZ -eq $sysIana) {
    Write-Ok "系统时区与 IP 所在时区一致 ($IP_TZ)"
    Add-Pts 20 1
  } else {
    Write-Bad ("时区不一致: IP 在 " + $IP_TZ + "，系统是 " + $sysIana)
    Write-Info "设置 -> 时间和语言 -> 日期和时间 -> 关「自动设置时区」-> 手动选对应城市"
    Add-Pts 20 0
  }
} else {
  Write-Warn "无法对比（缺时区数据）"
  Add-Pts 20 0
}

# 时间偏差（用 HTTP Date 头）
$diffSec = $null
try {
  $r = Invoke-WebRequest -Uri "https://www.cloudflare.com" -Method Head -TimeoutSec 10 -UseBasicParsing
  $dh = $r.Headers['Date']
  if ($dh -is [array]) { $dh = $dh[0] }
  if ($dh -is [datetime]) { $remoteUtc = ([datetime]$dh).ToUniversalTime() }
  else {
    $remoteUtc = [DateTimeOffset]::Parse([string]$dh, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime
  }
  $diffSec = [int](([datetime]::UtcNow - $remoteUtc).TotalSeconds)
} catch {}

if ($null -ne $diffSec) {
  $absDiff = [math]::Abs($diffSec)
  if ($absDiff -gt 86400) {
    Write-Warn "时间偏差无法判定（HTTP Date 解析异常，忽略本项）"
  } else {
    Write-Host ("  时间偏差    " + $diffSec + " 秒")
    if ($absDiff -le 120) { Write-Ok ("系统时间准确（偏差 " + $absDiff + "s）"); Add-Pts 10 1 }
    else { Write-Bad ("系统时间偏差 " + $diffSec + "s -> 开「自动设置时间」"); Add-Pts 10 0 }
  }
}
Write-Host ""

# ---------- 4. 语言 ----------
Write-Head "[4] 系统语言"
$culture = Get-Culture
$uiLang = (Get-UICulture).Name
Write-Host ("  系统区域    " + $culture.Name)
Write-Host ("  界面语言    " + $uiLang)
if ($culture.Name -like "en-*") {
  Write-Ok "英文环境"
  Add-Pts 10 1
} else {
  Write-Warn ("非英文（" + $culture.Name + "）-> 建议系统或浏览器语言设为 en-US")
  Add-Pts 10 0
}
Write-Host ""

# ---------- 5. IPv6 泄露 ----------
Write-Head "[5] IPv6 泄露检测"
$v6 = $null
try {
  $v6 = (Invoke-RestMethod -Uri "https://api6.ipify.org" -TimeoutSec 8 -UseBasicParsing)
  if ($v6 -isnot [string]) { $v6 = [string]$v6 }
  $v6 = $v6.Trim()
} catch { $v6 = $null }
if ($v6 -and $v6 -notmatch ':') { $v6 = $null }   # 不是 IPv6 格式就当没有

if (-not $v6) {
  Write-Ok "无 IPv6 出口（不会泄露）"
  Add-Pts 10 1
} else {
  Write-Host ("  IPv6        " + $v6)
  $v6c = $null
  try { $v6c = (Invoke-RestMethod -Uri ("http://ip-api.com/json/" + $v6 + "?fields=countryCode") -TimeoutSec 8 -UseBasicParsing).countryCode } catch {}
  if (-not $v6c) {
    try { $v6c = (Invoke-RestMethod -Uri ("https://ipwho.is/" + $v6) -TimeoutSec 8 -UseBasicParsing).country_code } catch {}
  }
  if (-not $v6c) {
    try { $v6c = (Invoke-RestMethod -Uri ("https://ipinfo.io/" + $v6 + "/json") -TimeoutSec 8 -UseBasicParsing).country } catch {}
  }

  if (-not $v6c) {
    Write-Warn ("IPv6 存在（" + $v6 + "）但三个数据源都查不到归属 -> 无法判定，不计分")
    Write-Info "想彻底干净：网卡属性里取消勾选「Internet 协议版本 6 (TCP/IPv6)」"
  } elseif ($v6c -eq $CC) {
    Write-Warn ("IPv6 出口 " + $v6 + "（" + $v6c + "）—— 与 IPv4 同国，属同一台机器，不算泄露")
    Write-Info "养号要求严格的话，可在网卡属性里取消勾选 IPv6"
    Add-Pts 10 0
  } else {
    Write-Bad ("IPv6 泄露! 出口 " + $v6 + "（" + $v6c + "），与 IPv4(" + $CC + ") 不一致")
    Write-Info "修法: 网络适配器 -> IPv6 -> 取消勾选, 或让代理接管 IPv6"
    Add-Pts 10 0
  }
}
Write-Host ""

# ---------- 6. IP 稳定性 ----------
Write-Head "[6] 出口 IP 稳定性"
$ips = @()
for ($i = 0; $i -lt 3; $i++) {
  try { $x = (Invoke-RestMethod -Uri "https://api.ipify.org" -TimeoutSec 8 -UseBasicParsing); if ($x) { $ips += ([string]$x).Trim() } } catch {}
}
$uniq = ($ips | Select-Object -Unique).Count
if ($uniq -eq 1) {
  Write-Ok "3 次采样一致（静态 IP）"
  Add-Pts 10 1
} elseif ($uniq -gt 1) {
  Write-Warn ("IP 会变（" + $uniq + " 个不同 IP）-> 动态 IP，养号有风险")
  Add-Pts 10 0
} else {
  Write-Warn "无法采样"
  Add-Pts 10 0
}
Write-Host ""

# ---------- 7. 延迟与抖动 ----------
Write-Head "[7] Claude 延迟与抖动"
$times = @()
if ($HasCurl) {
  for ($i = 0; $i -lt 5; $i++) {
    $o = (& curl.exe -o NUL -s -m 10 -w "%{time_total}" --max-redirs 3 "https://claude.ai/" 2>$null)
    if ($o -match '^[\d.]+$') {
      $ms = [int]([double]$o * 1000)
      if ($ms -gt 0) { $times += $ms }
    }
  }
} else {
  # 预热一次（PS 5.1 首次 IWR 会初始化 IE 引擎，不计入）
  try { Invoke-WebRequest -Uri "https://claude.ai/" -TimeoutSec 10 -UseBasicParsing | Out-Null } catch {}
  for ($i = 0; $i -lt 5; $i++) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try { Invoke-WebRequest -Uri "https://claude.ai/" -TimeoutSec 10 -UseBasicParsing | Out-Null } catch {}
    $sw.Stop()
    if ($sw.ElapsedMilliseconds -gt 0) { $times += [int]$sw.ElapsedMilliseconds }
  }
}
if ($times.Count -gt 0) {
  $avg = [int](($times | Measure-Object -Average).Average)
  $mn  = [int](($times | Measure-Object -Minimum).Minimum)
  $mx  = [int](($times | Measure-Object -Maximum).Maximum)
  $jit = $mx - $mn
  Write-Host ("  平均 " + $avg + "ms  最小 " + $mn + "ms  最大 " + $mx + "ms  抖动 " + $jit + "ms")
  if ($jit -le 150) { Write-Ok "延迟稳定"; Add-Pts 10 1 }
  elseif ($jit -le 400) { Write-Warn ("抖动偏大（" + $jit + "ms）"); Add-Pts 10 0 }
  else { Write-Bad ("抖动严重（" + $jit + "ms）-> 线路质量问题"); Add-Pts 10 0 }
} else {
  Write-Warn "无法测延迟"
  Add-Pts 10 0
}
Write-Host ""

# ---------- 8. Claude 连通性 ----------
Write-Head "[8] Claude 服务连通性"
$script:fail = 0
function Test-Url {
  param($url, $label)
  $code = "000"; $ms = 0
  if ($HasCurl) {
    $out = (& curl.exe -o NUL -s -m 15 -w "%{http_code} %{time_total}" --max-redirs 3 $url 2>$null)
    if ($out -match '^(\d{3})\s+([\d.]+)') {
      $code = $Matches[1]
      $ms = [int]([double]$Matches[2] * 1000)
    }
  } else {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
      $r = Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing -MaximumRedirection 3
      $code = [string]([int]$r.StatusCode)
    } catch {
      if ($_.Exception.Response) { try { $code = [string]([int]$_.Exception.Response.StatusCode) } catch {} }
    }
    $sw.Stop(); $ms = [int]$sw.ElapsedMilliseconds
  }

  $pad = $label.PadRight(22)
  if ($code -eq "000") {
    Write-Host ("  " + $pad + "不可达") -ForegroundColor Red
    $script:fail++
  } elseif ($code -eq "403") {
    Write-Host ("  " + $pad + $code + "  " + $ms + "ms  (CF 挡了非浏览器请求，属正常)") -ForegroundColor Green
  } elseif ([int]$code -ge 200 -and [int]$code -lt 400) {
    Write-Host ("  " + $pad + $code + "  " + $ms + "ms") -ForegroundColor Green
  } else {
    Write-Host ("  " + $pad + $code + "  " + $ms + "ms") -ForegroundColor Yellow
  }
}
Test-Url "https://claude.ai/" "claude.ai"
Test-Url "https://api.anthropic.com/" "api.anthropic.com"
Test-Url "https://www.anthropic.com/" "anthropic.com"
if ($script:fail -eq 0) { Write-Ok "Claude 相关域名全部可达"; Add-Pts 20 1 }
else { Write-Bad "有域名不可达（检查分流规则/节点）"; Add-Pts 20 0 }
Write-Host ""

# ---------- 9. Claude 支持地区 ----------
Write-Head "[9] Claude 支持地区"
$unsupported = @("CN","RU","IR","KP","SY","CU","BY","MM","SD","VE","TM","AF")
if ($CC) {
  if ($unsupported -contains $CC) {
    Write-Bad ($CC + " 属于 Claude 未开放地区（必须走代理）")
    Add-Pts 10 0
  } else {
    Write-Ok ($CC + " 属于 Claude 支持地区")
    Add-Pts 10 1
  }
} else {
  Write-Warn "无地区数据"
  Add-Pts 10 0
}
Write-Host ""

# ---------- 10. 浏览器侧 ----------
Write-Head "[10] 浏览器侧（需手动确认）"
Write-Info "WebRTC 泄露: 打开 https://ip.net.coffee/claude/ 看 WebRTC 一行"
Write-Info "  应为「未检测到泄露」；显示真实运营商 IP = 没关"
Write-Info "Chrome/Brave 扩展: WebRTC Leak Prevent -> 选 Disable non-proxied UDP (force proxy)"
Write-Info "Console 查时区: Intl.DateTimeFormat().resolvedOptions().timeZone"
Write-Info "UA 应与系统一致（Windows 用 Chrome/Edge for Windows，别用移动版 UA）"
Write-Host ""


# ---------- 11. DNS 出口 ----------
Write-Head "[11] DNS 出口检测"
$sysDns = @()
$dnsExit = $null
$ecs = $null
try {
  $sysDns = (Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop |
             Where-Object { $_.ServerAddresses } |
             Select-Object -ExpandProperty ServerAddresses) | Select-Object -Unique
} catch {}
if ($sysDns) { Write-Host ("  系统 DNS    " + ($sysDns -join ' ')) }

try {
  $rec = Resolve-DnsName -Name "o-o.myaddr.l.google.com" -Type TXT -ErrorAction Stop
  foreach ($r in $rec) {
    if ($r.Strings) {
      foreach ($one in $r.Strings) {
        if (-not $dnsExit -and $one -match '^\d+\.\d+\.\d+\.\d+$') { $dnsExit = $one }
        elseif ($one -match 'edns0-client-subnet\s+(\S+)') { $ecs = $Matches[1] }
      }
    }
  }
} catch {}

$dohUsed = $false
if (-not $dnsExit) {
  try {
    $j = Invoke-RestMethod -Uri "https://dns.google/resolve?name=o-o.myaddr.l.google.com&type=TXT" -TimeoutSec 8 -UseBasicParsing
    foreach ($a in $j.Answer) {
      if ($a.data -match '^"?(\d+\.\d+\.\d+\.\d+)"?$') { $dnsExit = $Matches[1]; $dohUsed = $true; break }
      if ($a.data -match 'edns0-client-subnet\s+(\S+)') { $ecs = $Matches[1] }
    }
  } catch {}
}

if (-not $dnsExit) {
  Write-Info "取不到解析器出口 IP（开了 DoH / 代理接管 DNS 时很常见，不代表有问题）"
  Write-Info "最准的验证：浏览器打开 https://ip.net.coffee/claude/ 看「DNS 泄露」一行"
} else {
  if ($dohUsed) { Write-Host ("  解析器出口  " + $dnsExit + "  (经 DoH 查询，参考)") }
  else { Write-Host ("  解析器出口  " + $dnsExit) }
  if ($ecs) { Write-Info ("EDNS 客户端网段 " + $ecs + "（若这里出现你家宽带网段，说明 DNS 把真实位置告诉了对方）") }
  $dInfo = $null
  try { $dInfo = Invoke-RestMethod -Uri ("http://ip-api.com/json/" + $dnsExit + "?fields=countryCode,country,as") -TimeoutSec 8 -UseBasicParsing } catch {}
  if ($dInfo -and $dInfo.countryCode) {
    Write-Host ("  解析器归属  " + $dInfo.countryCode + "  " + $dInfo.as)
    if ($dInfo.countryCode -eq "CN") {
      Write-Bad ("DNS 解析器在中国（" + $dInfo.as + "）-> 走代理时就是 DNS 泄露")
      Write-Info "修法：客户端开「远程 DNS」/ fake-ip；浏览器开 Secure DNS 选 Cloudflare"
      Add-Pts 10 0
    } elseif ($CC -and $dInfo.countryCode -eq $CC) {
      Write-Ok ("DNS 解析器与业务 IP 同国（" + $dInfo.countryCode + "）")
      Add-Pts 10 1
    } else {
      Write-Warn ("DNS 解析器在 " + $dInfo.countryCode + "，业务 IP 在 " + $CC + " -> 不同国，不够干净")
      Write-Info "修法：把 DNS 也走代理（DoH + detour），或浏览器 Secure DNS 选 Cloudflare"
      Add-Pts 10 0
    }
  } else {
    Write-Info "解析器归属查询失败，本项不计分"
  }
}
Write-Host ""

# ---------- 总分 ----------
$pct = 0
if ($script:Max -gt 0) { $pct = [int]($script:Score * 100 / $script:Max) }
Write-Host "============ 总分 ============" -ForegroundColor Cyan
$verdict = "较差 - 按上面提示逐项修"; $vc = "Red"
if ($pct -ge 85) { $verdict = "优秀 - 环境干净"; $vc = "Green" }
elseif ($pct -ge 60) { $verdict = "一般 - 有可改进项"; $vc = "Yellow" }
Write-Host ("  " + $script:Score + " / " + $script:Max + "  (" + $pct + "%)  " + $verdict) -ForegroundColor $vc
Write-Host ""
Write-Info ("报告时间: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss"))
Write-Info "本脚本只读取信息，不修改系统、不上传数据"
Write-Host ""
