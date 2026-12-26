# check-hosts

**境外获取 + 国内段优先**：定时在 **GitHub Actions（境外）** 上探测被 SNI 拦截的域名（GitHub 域名族、
TMDB、Telegram 等）的完整候选 IP 池，选 IP 时**优先命中国内实测稳定段**，产出**国内可用**的
DNS rebind 规则（`<IPv4> <FQDN>`），供 **AdGuard Home** 或任意 hosts 机制使用。

## 为什么"境外获取"+"国内段优先"

境外（GitHub CI）到 GitHub 全通，能拿到完整候选池；但**哪个 IP 国内可用，境外判不出来**——
同一个 IP 境外通、国内可能被 GFW 拦。所以脚本选 IP 时优先命中 `CN_PREFIXES` 里
"本地实测过、国内稳定可达"的段（如 `20.205.243.x`）。若本轮无国内段命中，才退回全局最佳。

GFW 在 **SNI 层概率性拦截**（TCP 443 能建立，一发 `github.com` 的 SNI 就 RST），加上主域 DNS
多 A 记录轮询（池里混着可达/不可达 IP），表现为「一会通、一会不通」。本项目按**成功率**而非
「单次最快」挑 IP。

## 工作原理

1. 用 **DoH**（阿里 `223.5.5.5` / `doh.pub` / `alidns`）取域名完整 A 记录候选池，绕开被污染的本地 DNS
2. 对每个候选 IP 用 `curl --resolve` 连测 `SCORES` 次真实 **HTTPS（443 + SNI）握手**
3. 选 IP：**国内段（`CN_PREFIXES`）优先**，同段内成功率最高、同成功率总耗时最少；无国内段命中则退全局最佳
4. 某域名本轮无可达 IP 时**沿用上次结果**，避免规则被清空
5. 输出**纯 IPv4**（GitHub 的 IPv6 段国内不可达，刻意屏蔽 AAAA）

零依赖：仅需 POSIX sh + `curl`。

## 自动生成（GitHub CI）

`.github/workflows/main.yml` 每小时跑 `sh rebind.sh hosts` 并自动 commit `hosts`。
CI 在境外 VM 上**获取候选池 + 国内段优先选择**，产出即国内可用。

> 直接下载使用：`https://raw.githubusercontent.com/<账号>/check_hosts/main/hosts`

**维护国内段（重要）**：白名单在 `rebind.sh` 顶部 `CN_PREFIXES`。更新方法——在本地出口网络实测，
确认新段可达就加、确认失效就移除。`185.199.x`（raw 域所在段）国内 SNI 全拦，刻意不纳入。

## 本地手动运行（可选）

```bash
sh rebind.sh [输出文件]   # 默认输出 ./hosts
```

域名清单维护在同目录 `domains.txt`（每行一个域名，`#` 为注释）；缺失时自动回退内置 GitHub 族。

可调环境变量：`SCORES`（每个候选 IP 连测次数，默认 2）、`TM`（单次握手超时秒，默认 8）。

## 喂给 AdGuard Home（iStoreOS / OpenWrt）

```bash
opkg update && opkg install curl
mkdir -p /etc/AdGuardHome
sh rebind.sh /etc/AdGuardHome/dns_rebind_hosts.txt   # ADG 原生 rebind 文件
/etc/init.d/adguardhome restart
```

`/etc/crontabs/root` 定期更新：

```cron
0 6 * * * /bin/sh /etc/rebind.sh /etc/AdGuardHome/dns_rebind_hosts.txt >/dev/null 2>&1; /etc/init.d/adguardhome restart
```

> ⚠️ 不要用 ADG 的「外部 rebind 列表 URL」指向 `raw.githubusercontent.com` —— 该域 SNI 全被拦，
> ADG 自己也拉不到。本地生成 + 本地文件落地才是闭环。

## 已知边界

- 国内段优先能消掉「命中被拦 IP」这半壁问题，成功率明显提升；
- 但 GFW 拦截存在**时间窗口**，全拦时段即便国内段也连不通。
  需要接近 100% 稳定时，把 GitHub 域名族走**代理分流**（Clash / OpenClash / PassWall）。

## License

MIT. See [LICENSE](LICENSE).
