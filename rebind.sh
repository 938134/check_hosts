#!/bin/sh
# =============================================================================
# rebind.sh — check-hosts 核心脚本
# 产出"国内可用"的 DNS rebind 规则(<IPv4> <FQDN>),供 AdGuard Home 使用
#
# 背景:GitHub 等主域 DNS 多 A 记录轮询,池里混着可达/不可达 IP;GFW 在 SNI 层概率性拦截。
#
# 关键设计 —— "境外获取 + 国内段优先"
#   脚本设计在 GitHub Actions(境外 VM)上跑:境外到 GitHub 全通,能拿到完整候选 IP 池。
#   但"国内可用"境外判不出来,故选 IP 时优先命中 CN_PREFIXES 里"本地实测过、国内稳定可达"
#   的 IP 段;若本轮没有国内段命中,才退回全局最佳。白名单在下方 CN_PREFIXES 维护。
#
# 零依赖:仅需 POSIX sh + curl  (iStoreOS 部署: opkg install curl)
# 用法:  sh rebind.sh [输出文件]          # 默认输出 ./hosts
# 说明:  域名清单读同目录 domains.txt;缺失时用内置 GitHub 族兜底
# 回退:  域名本轮无可达 IP 时沿用上次结果,避免规则被清空
# =============================================================================

BASE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$BASE/hosts}"
SCORES="${SCORES:-2}"        # 每个候选 IP 连测次数(选稳定性,非单次最快)
TM="${TM:-8}"               # 单次握手超时(秒)

# ---------- 国内已验证稳定段(本地实测确认,国内可稳定直连) ----------
# 境外选 IP 时优先命中这些段,这是"产出国内可用"的关键。
# 维护:在本机/路由跑一次实测,把新确认可达的段加进来;确认失效的段及时移除。
# 注意:185.199.x(raw.githubusercontent.com 所在段)国内 SNI 全拦,刻意不纳入。
# 140.82.112/113/114.x 实测国内 SNI 全拦,移除;20.6.7.x / 57.155.223.x 仅时段性可达,不纳入确证段。
# 确证国内稳定可达:20.205.243.x(github.com/api/codeload 多次实测 200);20.247.166.x(端到端下载成功,时段性)。
CN_PREFIXES="20.205.243. 20.247.166."

# 域名清单:优先读 domains.txt,否则内置 GitHub 族兜底
if [ -f "$BASE/domains.txt" ]; then
    DOMAINS=$(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$BASE/domains.txt" | tr -d '\r' | tr '\n' ' ')
else
    DOMAINS="github.com api.github.com codeload.github.com raw.githubusercontent.com objects.githubusercontent.com gist.githubusercontent.com release-assets.githubusercontent.com avatars.githubusercontent.com camo.githubusercontent.com"
fi

# DoH 端点(拿完整候选 IP 池,绕开被污染的本地 DNS)
DOH_LIST="https://223.5.5.5/resolve https://doh.pub/dns-query https://dns.alidns.com/resolve"

TMPF=$(mktemp -t ghreb.XXXXXX) || exit 1
KEEP=$(mktemp -t ghreb.XXXXXX) || exit 1
PROBE=$(mktemp -t ghreb.XXXXXX) || exit 1
: > "$TMPF"

# ---------- 读取上一轮结果(回退用) ----------
[ -f "$OUT" ] && grep -v '^#' "$OUT" 2>/dev/null | grep -v '^[[:space:]]*$' > "$KEEP"

# ---------- 已知国内段(实测确证,直测补充) ----------
# 境外 DoH 返回的池里不含国内段,故对确证域名直接补测国内段 IP,保证"国内段优先"有候选。
# 这些 IP 均经境内多次实测 200/301 稳定可达(20.205.243.x 为 GitHub 中国节点段)。
cn_for_domain() {
    case "$1" in
        github.com)        printf '%s' "20.205.243.166" ;;
        api.github.com)    printf '%s' "20.205.243.168" ;;
        codeload.github.com) printf '%s' "20.205.243.165" ;;
        *)                 printf '%s' "" ;;
    esac
}

# ---------- 解析域名 A 记录 ----------
resolve_ips() {
    _d="$1"; _found=""
    for _ep in $DOH_LIST; do
        _json=$(curl -4 -s --max-time 10 "$_ep?name=$_d&type=A" 2>/dev/null)
        [ -z "$_json" ] && continue
        _ips=$(printf '%s' "$_json" \
            | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}' \
            | sort -u | tr '\n' ' ')
        [ -n "$_ips" ] && { _found="$_ips"; break; }
    done
    printf '%s' "$_found"
}

# ---------- 实测 HTTPS(SNI)握手,连测 SCORES 次 ----------
# 输出 "成功次数 总耗时";全失败输出 "0 0"
probe() {
    _d="$1"; _i="$2"; _ok=0; _sum=0; _n=0
    while [ "$_n" -lt "$SCORES" ]; do
        _r=$(curl -4 -s -o /dev/null --max-time "$TM" \
            --resolve "$_d:443:$_i" \
            -w '%{http_code} %{time_total}' "https://$_d" 2>/dev/null)
        _code=${_r%% *}
        _t=${_r##* }
        if [ -n "$_code" ] && [ "$_code" != "000" ]; then
            _ok=$((_ok + 1))
            _sum=$(awk -v a="$_sum" -v b="$_t" 'BEGIN { print a + b }')
        fi
        _n=$((_n + 1))
    done
    printf '%s %s' "$_ok" "$_sum"
}

# ---------- 选 IP:国内段优先 ----------
# 输入行格式: ok sum ip ;输出: ip ok sum 来源(CN=国内段命中 / GLOBAL=全局最佳)
pick() {
    awk -v PFX="$CN_PREFIXES" '
    BEGIN { n = split(PFX, arr, " ") }
    {
        ok = $1 + 0; sum = $2 + 0; ip = $3
        if (ok <= 0) next
        iscn = 0
        for (i = 1; i <= n; i++) if (index(ip, arr[i]) == 1) { iscn = 1; break }
        if (iscn && (ok > c_ok || (ok == c_ok && sum < c_sum))) { c_ok = ok; c_sum = sum; c_ip = ip }
        if (ok > g_ok || (ok == g_ok && sum < g_sum)) { g_ok = ok; g_sum = sum; g_ip = ip }
    }
    END {
        if (c_ok > 0)     print c_ip " " c_ok " " c_sum " CN"
        else if (g_ok > 0) print g_ip " " g_ok " " g_sum " GLOBAL"
    }' "$1"
}

# ---------- 主循环 ----------
echo "### 开始探测 (输出: $OUT, 每 IP 连测 $SCORES 次, 国内段优先) ###"
for d in $DOMAINS; do
    : > "$PROBE"
    _cand=$(resolve_ips "$d")
    _cn=$(cn_for_domain "$d")
    [ -n "$_cn" ] && _cand="${_cand} ${_cn}"
    [ -z "$_cand" ] && echo "DNSFAIL $d (DoH 未取到 A 记录)"
    for ip in $_cand; do
        set -- $(probe "$d" "$ip")
        printf '%s %s %s\n' "$1" "$2" "$ip" >> "$PROBE"
    done
    _res=$(pick "$PROBE")
    if [ -n "$_res" ]; then
        set -- $_res
        _best=$1; _bestok=$2; _bestsum=$3; _src=$4
        printf '%-20s %s\n' "$_best" "$d" >> "$TMPF"
        echo "$_src  $d -> $_best (成功 $_bestok/$SCORES, 总耗时 ${_bestsum}s)"
    else
        _old=$(awk -v dd="$d" '$2 == dd { print $1; exit }' "$KEEP" 2>/dev/null)
        if [ -n "$_old" ]; then
            printf '%-20s %s\n' "$_old" "$d" >> "$TMPF"
            echo "KEEP  $d -> $_old (本轮无可达 IP,沿用上次)"
        else
            echo "MISS  $d (无可达 IP,且无历史结果)"
        fi
    fi
done

# ---------- 写出 ----------
mkdir -p "$(dirname "$OUT")" 2>/dev/null
if [ -s "$TMPF" ]; then
    {
        echo "# Generated by check-hosts rebind.sh at $(date '+%Y-%m-%dT%H:%M:%S')"
        echo "# Format: <IPv4> <FQDN>  -- IPv4 only; 已按国内已验证段优先选择"
        cat "$TMPF"
    } > "$OUT"
    echo "=== 已写出: $OUT ==="
    grep -v '^#' "$OUT"
fi

rm -f "$TMPF" "$KEEP" "$PROBE"
exit 0
