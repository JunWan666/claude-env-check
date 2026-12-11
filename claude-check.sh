#!/usr/bin/env bash
# ============================================================
#  Claude 环境自检 v2 · by Xiaoyu
#  curl -fsSL <url> | bash                # 完整检测
#  curl -fsSL <url> | bash -s -- --quick   # 快速（跳过耗时项）
#  curl -fsSL <url> | bash -s -- --json    # 输出 JSON
#  只读取信息，不修改系统，不上传任何数据
#  仓库: https://github.com/JunWan666/claude-env-check
# ============================================================
set -u

QUICK=0; JSON=0
for a in "$@"; do
  case "$a" in
    --quick) QUICK=1 ;;
    --json)  JSON=1 ;;
  esac
done

if [ -t 1 ] && [ "$JSON" -eq 0 ]; then
  G='\033[0;32m'; R='\033[0;31m'; Y='\033[0;33m'; C='\033[0;36m'; D='\033[0;90m'; N='\033[0m'; B='\033[1m'
else
  G=''; R=''; Y=''; C=''; D=''; N=''; B=''
fi

ok()   { [ "$JSON" -eq 1 ] && return; printf "  ${G}✅ %s${N}\n" "$1"; }
bad()  { [ "$JSON" -eq 1 ] && return; printf "  ${R}❌ %s${N}\n" "$1"; }
warn() { [ "$JSON" -eq 1 ] && return; printf "  ${Y}⚠️  %s${N}\n" "$1"; }
info() { [ "$JSON" -eq 1 ] && return; printf "  ${D}%s${N}\n" "$1"; }
head_() { [ "$JSON" -eq 1 ] && return; printf "${B}%s${N}\n" "$1"; }

SCORE=0; MAX=0
add() { MAX=$((MAX + $1)); if [ "${2:-0}" -eq 1 ]; then SCORE=$((SCORE + $1)); fi; }

JR=""
jadd() { JR="${JR}\"$1\":$2,"; }

if [ "$JSON" -eq 0 ]; then
  printf "\n${B}${C}"
  cat <<'BANNER'
  ╔════════════════════════════════════════════╗
  ║   Claude 环境自检 v3  ·  by Xiaoyu  🐟        ║
  ╚════════════════════════════════════════════╝
BANNER
  printf "${N}\n"
fi

command -v curl >/dev/null 2>&1 || { printf "${R}缺少 curl${N}\n"; exit 1; }

# ============ 1. 出口 IP ============
head_ "[1] 出口 IP 与归属"
RESP=$(curl -fsS -m 12 "http://ip-api.com/json/?fields=status,country,countryCode,regionName,city,isp,org,as,timezone,query,proxy,hosting,mobile" 2>/dev/null || true)
J()  { printf '%s' "$RESP" | sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" | head -1; }
JB() { printf '%s' "$RESP" | sed -n "s/.*\"$1\":\(true\|false\).*/\1/p" | head -1; }

IP=$(J query); [ -z "$IP" ] && IP=$(curl -fsS -m 8 https://api.ipify.org 2>/dev/null || echo "未知")
CC=$(J countryCode); COUNTRY=$(J country); CITY=$(J city); REGION=$(J regionName)
ISP=$(J isp); ORG=$(J org); ASN=$(J as); IP_TZ=$(J timezone)
PROXY=$(JB proxy); HOSTING=$(JB hosting); MOBILE=$(JB mobile)

if [ -n "$COUNTRY" ]; then
  if [ "$JSON" -eq 0 ]; then
    printf "  IP          ${B}%s${N}\n" "$IP"
    printf "  位置        %s %s / %s / %s\n" "$CC" "$COUNTRY" "$REGION" "$CITY"
    printf "  运营商      %s\n" "${ISP:-未知}"
    printf "  ASN         %s\n" "${ASN:-未知}"
  fi
  jadd ip "\"$IP\""; jadd country "\"${CC:-}\""; jadd city "\"${CITY:-}\""; jadd asn "\"${ASN:-}\""
else
  warn "ip-api 查询失败，仅拿到 IP: $IP"
fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 2. IP 质量 ============
head_ "[2] IP 质量判定"
ALL="$ASN $ORG $ISP"
CLOUD_RE='Amazon|AWS|Google|Microsoft|Azure|DigitalOcean|Vultr|Linode|Akamai|Hetzner|OVH|Oracle|Alibaba|Aliyun|Tencent|NetLab|ColoCrossing|HostHatch|RackNerd|Contabo|Scaleway|Leaseweb|Zenlayer|Cogent|Zayo|Hurricane|HostPapa|SimpleCloud|TAIPEI101|Psychz|BuyVM|Frantech|UCloud|Kaopu|Sharktech|Multacom|Eons|Clouvider'
HOME_RE='Comcast|AT&T|Verizon|Charter|Spectrum|Cox|CenturyLink|Lumen|T-Mobile|Deutsche Telekom|KDDI|NTT|Softbank|Orange|Vodafone|Bell|Rogers|Telstra|Virgin|AviationAI'
IS_CLOUD=0; IS_HOME=0
printf '%s' "$ALL" | grep -qiE "$CLOUD_RE" && IS_CLOUD=1
printf '%s' "$ALL" | grep -qiE "$HOME_RE"  && IS_HOME=1

if [ "$HOSTING" = "true" ] || { [ "$IS_CLOUD" -eq 1 ] && [ "$IS_HOME" -eq 0 ]; }; then
  bad "机房 / IDC IP → Claude 风控打折"; info "依据：${ISP:-未知}（${ASN:-未知}）"; add 25 0
  jadd ip_type "\"datacenter\""
elif [ "$IS_HOME" -eq 1 ]; then
  ok "住宅 / 家宽 IP（${ISP:-未知}）"; add 25 1
  jadd ip_type "\"residential\""
elif [ "$HOSTING" = "false" ]; then
  warn "标记为非机房，但运营商不是典型家宽"; add 25 0
  jadd ip_type "\"unknown\""
else
  warn "无法判定 IP 类型"; add 25 0
  jadd ip_type "\"unknown\""
fi

if [ "$PROXY" = "true" ]; then bad "被识别为 代理 / VPN"; add 25 0; jadd proxy_detected "true"
elif [ "$PROXY" = "false" ]; then ok "未被识别为 代理 / VPN"; add 25 1; jadd proxy_detected "false"
else ok "代理检测：数据源未返回（无证据表明是代理，按通过）"; add 25 1; jadd proxy_detected "null"; fi

[ "$MOBILE" = "true" ] && info "被标记为移动网络（mobile=true）"
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 3. 时区 / 时间 ============
head_ "[3] 时区与时间"
SYS_TZ=$( (readlink /etc/localtime 2>/dev/null | sed 's|.*zoneinfo/||') || true )
[ -z "$SYS_TZ" ] && SYS_TZ=$(date +%Z 2>/dev/null || echo "")
SYS_OFF=$(date +%z 2>/dev/null || echo "")
if [ "$JSON" -eq 0 ]; then
  printf "  IP 时区     %s\n" "${IP_TZ:-未知}"
  printf "  系统时区    %s (UTC%s)\n" "${SYS_TZ:-未知}" "${SYS_OFF:-?}"
  printf "  系统时间    %s\n" "$(date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null)"
fi
if [ -n "$IP_TZ" ] && [ -n "$SYS_TZ" ]; then
  CITY_TZ=$(printf '%s' "$IP_TZ" | sed 's|.*/||')
  if [ "$IP_TZ" = "$SYS_TZ" ] || printf '%s' "$SYS_TZ" | grep -qi "$CITY_TZ"; then
    ok "时区一致"; add 20 1; jadd tz_match "true"
  else
    bad "时区不一致：IP 在 ${IP_TZ}，系统是 ${SYS_TZ}"
    info "macOS: 系统设置 → 通用 → 日期与时间 → 关自动 → 选对应城市"
    info "Linux: sudo timedatectl set-timezone ${IP_TZ}"
    add 20 0; jadd tz_match "false"
  fi
else
  warn "无法对比时区"; add 20 0
fi

RDATE=$(curl -sI -m 10 https://www.cloudflare.com 2>/dev/null | grep -i '^date:' | sed 's/^[Dd]ate: //' | tr -d '\r')
if [ -n "$RDATE" ]; then
  LSTAMP=$(date -u +%s 2>/dev/null)
  RSTAMP=$(date -u -d "$RDATE" +%s 2>/dev/null)
  [ -z "$RSTAMP" ] && RSTAMP=$(TZ=UTC date -j -f "%a, %d %b %Y %H:%M:%S GMT" "$RDATE" +%s 2>/dev/null)
  [ -z "$RSTAMP" ] && RSTAMP=$(TZ=UTC date -j -f "%a, %d %b %Y %H:%M:%S %Z" "$RDATE" +%s 2>/dev/null)
  if [ -n "$RSTAMP" ]; then
    DIFF=$(( LSTAMP - RSTAMP )); ABS=$DIFF; [ "$ABS" -lt 0 ] && ABS=$(( -ABS ))
    # 防御：解析出错时差值会离谱（如整时区偏移），此时判为"无法判定"而非报错
    if [ "$ABS" -gt 86400 ]; then
      warn "时间偏差无法判定（HTTP Date 解析异常，可忽略本项）"
      DIFF=""; ABS=""
    fi
    [ "$JSON" -eq 0 ] && printf "  时间偏差    %s 秒\n" "$DIFF"
    if [ -n "$ABS" ]; then
      if [ "$ABS" -le 120 ]; then ok "系统时间准确（偏差 ${ABS}s）"; add 10 1; jadd time_offset "$DIFF"
      else bad "系统时间偏差 ${DIFF}s → 开「自动设置时间」"; add 10 0; jadd time_offset "$DIFF"; fi
    fi
  fi
fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 4. 语言 ============
head_ "[4] 系统语言"
LANG_V="${LANG:-${LC_ALL:-}}"
[ -z "$LANG_V" ] && LANG_V=$(defaults read -g AppleLocale 2>/dev/null || echo "")
[ "$JSON" -eq 0 ] && printf "  LANG        %s\n" "${LANG_V:-未知}"
case "$LANG_V" in
  en_US*|en_GB*|en_*) ok "英文环境"; add 10 1; jadd lang "\"en\"" ;;
  "") warn "无法读取"; add 10 0; jadd lang "\"unknown\"" ;;
  *) warn "非英文（${LANG_V}）→ 建议浏览器语言设为 en-US"; add 10 0; jadd lang "\"$LANG_V\"" ;;
esac
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 5. IPv6 泄露 ============
head_ "[5] IPv6 泄露检测"
V6=$(curl -6 -fsS -m 8 https://api6.ipify.org 2>/dev/null || true)
case "$V6" in *:*) ;; *) V6="" ;; esac   # 不是 IPv6 格式就当没有
if [ -z "$V6" ]; then
  ok "无 IPv6 出口（不会泄露）"; add 10 1; jadd ipv6 "\"none\""
else
  [ "$JSON" -eq 0 ] && printf "  IPv6        %s\n" "$V6"
  if [ -n "$IP" ] && [ "$V6" = "$IP" ]; then
    ok "IPv6 与业务 IP 一致"; add 10 1; jadd ipv6 "\"$V6\""
  else
    V6C=$(curl -fsS -m 8 "http://ip-api.com/json/$V6?fields=countryCode" 2>/dev/null | sed -n 's/.*"countryCode":"\([^"]*\)".*/\1/p')
    if [ "$V6C" = "$CC" ] && [ -n "$CC" ]; then
      warn "IPv6 出口 ${V6}（${V6C}）—— 与 IPv4 同国，仍可能是真实线路"
      info "若养号要求严格，建议系统里关闭 IPv6"
      add 10 0; jadd ipv6 "\"$V6\""
    else
      bad "IPv6 泄露！出口 ${V6}（${V6C:-未知}），与 IPv4($CC) 不一致"
      info "修法：系统关闭 IPv6，或让代理接管 IPv6（Clash TUN）"
      add 10 0; jadd ipv6 "\"$V6\""
    fi
  fi
fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 6/7. 稳定性与延迟（耗时项）============
if [ "$QUICK" -eq 0 ]; then
  head_ "[6] 出口 IP 稳定性"
  IPS=""
  for i in 1 2 3; do
    X=$(curl -fsS -m 8 https://api.ipify.org 2>/dev/null || true)
    [ -n "$X" ] && IPS="$IPS $X"
  done
  UNIQ=$(printf '%s\n' $IPS | sort -u | wc -l | tr -d ' ')
  if [ "$UNIQ" -eq 1 ]; then
    ok "3 次采样一致（静态 IP）"; add 10 1; jadd ip_stable "true"
  elif [ "$UNIQ" -gt 1 ]; then
    warn "IP 会变（$UNIQ 个不同 IP）→ 动态 IP，养号有风险"; add 10 0; jadd ip_stable "false"
  else
    warn "无法采样"; add 10 0
  fi
  [ "$JSON" -eq 0 ] && printf "\n"

  head_ "[7] Claude 延迟与抖动"
  TIMES=""
  for i in 1 2 3 4 5; do
    T=$(curl -o /dev/null -s -m 10 -w "%{time_total}" https://claude.ai/ 2>/dev/null || echo "")
    [ -n "$T" ] && [ "$T" != "0.000000" ] && TIMES="$TIMES $T"
  done
  if [ -n "$TIMES" ]; then
    STAT=$(printf '%s\n' $TIMES | awk '{s+=$1; if(NR==1||$1<mn)mn=$1; if($1>mx)mx=$1} END{if(NR>0)printf "%.0f %.0f %.0f", s/NR*1000, mn*1000, mx*1000}')
    AVG=$(printf '%s' "$STAT" | awk '{print $1}')
    MN=$(printf '%s' "$STAT" | awk '{print $2}')
    MX=$(printf '%s' "$STAT" | awk '{print $3}')
    JIT=$(( MX - MN ))
    [ "$JSON" -eq 0 ] && printf "  平均 %sms  最小 %sms  最大 %sms  抖动 %sms\n" "$AVG" "$MN" "$MX" "$JIT"
    jadd latency_avg "$AVG"; jadd latency_jitter "$JIT"
    if [ "$JIT" -le 150 ]; then ok "延迟稳定"; add 10 1
    elif [ "$JIT" -le 400 ]; then warn "抖动偏大（${JIT}ms）"; add 10 0
    else bad "抖动严重（${JIT}ms）→ 线路质量问题"; add 10 0; fi
  else
    warn "无法测延迟"; add 10 0
  fi
  [ "$JSON" -eq 0 ] && printf "\n"
fi

# ============ 8. Claude 连通性 ============
head_ "[8] Claude 服务连通性"
FAIL=0
t() {
  local out code ms
  out=$(curl -o /dev/null -s -m 15 -w "%{http_code} %{time_total}" "$1" 2>/dev/null || echo "000 0")
  code=$(printf '%s' "$out" | awk '{print $1}'); ms=$(printf '%s' "$out" | awk '{printf "%.0f", $2*1000}')
  if [ "$JSON" -eq 0 ]; then
    case "$code" in
      000) printf "  %-22s ${R}不可达${N}\n" "$2" ;;
      2*|3*) printf "  %-22s ${G}%s${N}  %sms\n" "$2" "$code" "$ms" ;;
      403) printf "  %-22s ${G}%s${N}  %sms ${D}(CF 挡非浏览器请求，正常)${N}\n" "$2" "$code" "$ms" ;;
      *) printf "  %-22s ${Y}%s${N}  %sms\n" "$2" "$code" "$ms" ;;
    esac
  fi
  [ "$code" = "000" ] && FAIL=1
}
t "https://claude.ai/" "claude.ai"
t "https://api.anthropic.com/" "api.anthropic.com"
t "https://www.anthropic.com/" "anthropic.com"
if [ "$FAIL" -eq 0 ]; then ok "全部可达"; add 20 1; jadd claude_reachable "true"
else bad "有域名不可达（查分流规则/节点）"; add 20 0; jadd claude_reachable "false"; fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 9. Claude 支持地区 ============
head_ "[9] Claude 支持地区"
UNSUPPORTED="CN RU IR KP SY CU BY MM SD VE TM AF"
HIT=0
if [ -n "$CC" ]; then
  for u in $UNSUPPORTED; do [ "$CC" = "$u" ] && HIT=1 && break; done
  if [ "$HIT" -eq 1 ]; then
    bad "$CC 属于 Claude 未开放地区（必须走代理）"; add 10 0; jadd region_supported "false"
  else
    ok "$CC 属于 Claude 支持地区"; add 10 1; jadd region_supported "true"
  fi
else
  warn "无地区数据"; add 10 0
fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 10. 浏览器侧 ============
head_ "[10] 浏览器侧（手动确认）"
info "WebRTC：https://ip.net.coffee/claude/ → «WebRTC» 应为未检测到泄露"
info "Chrome/Brave 扩展：WebRTC Leak Prevent → Disable non-proxied UDP (force proxy)"
info "Console 验时区/语言：Intl.DateTimeFormat().resolvedOptions().timeZone / navigator.language"
info "UA 应与系统一致（Mac 别用移动版 UA）"
[ "$JSON" -eq 0 ] && printf "\n"


# ============ 11. DNS 出口（新增 v3）============
head_ "[11] DNS 出口检测"
SYS_DNS=""
if command -v scutil >/dev/null 2>&1; then
  SYS_DNS=$(scutil --dns 2>/dev/null | sed -n 's/.*nameserver\[[0-9]*\] : \([0-9.]*\).*/\1/p' | sort -u | tr '\n' ' ')
fi
if [ -z "$SYS_DNS" ] && [ -f /etc/resolv.conf ]; then
  SYS_DNS=$(grep -E '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print $2}' | tr '\n' ' ')
fi
[ "$JSON" -eq 0 ] && [ -n "$SYS_DNS" ] && printf "  系统 DNS    %s\n" "$SYS_DNS"

DNS_EXIT=""; ECS=""
if command -v dig >/dev/null 2>&1; then
  # o-o.myaddr.l.google.com → 返回「哪台解析器在替你查」（第一行是解析器出口 IP）
  _D=$(dig +short +time=3 +tries=1 TXT o-o.myaddr.l.google.com 2>/dev/null)
  DNS_EXIT=$(printf '%s' "$_D" | tr -d '"' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
  ECS=$(printf '%s' "$_D" | tr -d '"' | grep -i 'edns0-client-subnet' | awk '{print $2}' | head -1)
fi
if [ -z "$DNS_EXIT" ] && command -v dig >/dev/null 2>&1; then
  DNS_EXIT=$(dig +short +time=3 +tries=1 TXT whoami.akamai.net 2>/dev/null | tr -d '"' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)
fi
if [ -z "$DNS_EXIT" ] && command -v nslookup >/dev/null 2>&1; then
  DNS_EXIT=$(nslookup -type=TXT o-o.myaddr.l.google.com 2>/dev/null | grep -oE '"[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+"' | tr -d '"' | head -1)
fi
DOH_USED=0
if [ -z "$DNS_EXIT" ]; then
  # 系统解析器不可达（代理环境常见）→ 用 DoH 测一条真实路径
  _J=$(curl -s -m 8 'https://dns.google/resolve?name=o-o.myaddr.l.google.com&type=TXT' 2>/dev/null)
  _TMP=$(printf '%s' "$_J" | grep -oE '"data":"[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+"' | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+')
  if [ -n "$_TMP" ]; then
    DNS_EXIT="$_TMP"; DOH_USED=1
    _E=$(printf '%s' "$_J" | grep -oE 'edns0-client-subnet [0-9./]+' | awk '{print $2}' | head -1)
    [ -n "$_E" ] && ECS="$_E"
  fi
fi

if [ -z "$DNS_EXIT" ]; then
  info "取不到解析器出口 IP（开了 DoH / 代理接管 DNS 时很常见，不代表有问题）"
  info "最准的验证：浏览器打开 https://ip.net.coffee/claude/ 看「DNS 泄露」一行"
else
  if [ "$JSON" -eq 0 ]; then
    if [ "$DOH_USED" -eq 1 ]; then
      printf "  解析器出口  %s  %s\n" "$DNS_EXIT" "(经 DoH 查询，参考)"
    else
      printf "  解析器出口  %s\n" "$DNS_EXIT"
    fi
  fi
  if [ "$JSON" -eq 0 ] && [ -n "$ECS" ]; then
    info "EDNS 客户端网段 ${ECS}（若这里出现你家宽带网段，说明 DNS 把真实位置告诉了对方）"
  fi
  D_RESP=$(curl -fsS -m 8 "http://ip-api.com/json/$DNS_EXIT?fields=countryCode,country,as" 2>/dev/null || true)
  D_CC=$(printf '%s' "$D_RESP" | sed -n 's/.*"countryCode":"\([^"]*\)".*/\1/p')
  D_AS=$(printf '%s' "$D_RESP" | sed -n 's/.*"as":"\([^"]*\)".*/\1/p')
  [ "$JSON" -eq 0 ] && [ -n "$D_CC" ] && printf "  解析器归属  %s  %s\n" "$D_CC" "${D_AS:-}"
  if [ -n "$D_CC" ]; then
    jadd dns_exit "\"$DNS_EXIT\""
    if [ "$D_CC" = "CN" ]; then
      bad "DNS 解析器在中国（${D_AS:-CN}）→ 走代理时就是 DNS 泄露"
      info "修法：客户端开「远程 DNS」/ fake-ip；浏览器开 Secure DNS 选 Cloudflare"
      add 10 0
    elif [ -n "$CC" ] && [ "$D_CC" = "$CC" ]; then
      ok "DNS 解析器与业务 IP 同国（${D_CC}）"; add 10 1
    else
      warn "DNS 解析器在 ${D_CC}，业务 IP 在 ${CC:-未知} → 不同国，不够干净"
      info "修法：把 DNS 也走代理（DoH + detour），或浏览器 Secure DNS 选 Cloudflare"
      add 10 0
    fi
  else
    info "解析器归属查询失败，本项不计分"
  fi
fi
[ "$JSON" -eq 0 ] && printf "\n"

# ============ 输出 ============
PCT=$(( SCORE * 100 / (MAX > 0 ? MAX : 1) ))
if [ "$JSON" -eq 1 ]; then
  printf '{%s"score":%s,"max":%s,"percent":%s,"time":"%s"}\n' "$JR" "$SCORE" "$MAX" "$PCT" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  exit 0
fi
printf "${B}════════════ 总分 ════════════${N}\n"
printf "  ${B}%s / %s  (%s%%)${N}  " "$SCORE" "$MAX" "$PCT"
if [ "$PCT" -ge 85 ]; then printf "${G}优秀 — 环境干净${N}\n"
elif [ "$PCT" -ge 60 ]; then printf "${Y}一般 — 有可改进项${N}\n"
else printf "${R}较差 — 按上面提示逐项修${N}\n"; fi
printf "\n"
printf "  ${D}报告时间：%s${N}\n" "$(date '+%Y-%m-%d %H:%M:%S %Z')"
printf "  ${D}本脚本只读取信息，不修改系统、不上传任何数据${N}\n"
printf "  ${D}参数：--quick 跳过耗时项 | --json 机器可读${N}\n\n"
