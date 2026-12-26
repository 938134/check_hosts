# check-hosts

定时探测被 SNI 拦截的域名（GitHub 域名族、TMDB、Telegram 等）在**你本地网络**真实可达的 IPv4，
生成 DNS rebind 规则（`<IPv4> <FQDN>`），供 **AdGuard Home** 或任意 hosts 机制使用。

## 为什么换个 DNS 不够

以 GitHub 为例：主域在 DNS 上有多条 A 记录轮询，池里混着可达与不可达 IP；而 GFW 又会在
**SNI 层概率性拦截**（TCP 443 能建立，一发 `github.com` 的 SNI 就 RST）。两者叠加就表现为
「一会通、一会不通」。本项目按**成功率**而非「单次最快」挑 IP，并**在本地生成规则**，
不依赖被墙的下载通道。

## 工作原理

1. 用 **DoH**（阿里 `223.5.5.5` / `doh.pub` / `alidns`）取该域名的完整 A 记录候选池，绕开被污染的本地 DNS
2. 对每个候选 IP 用 `curl --resolve` 连测 `SCORES` 次真实 **HTTPS（443 + SNI）握手**
3. 选**成功率最高**、同成功率下**总耗时最少**的 IP
4. 某域名本轮无可达 IP 时**沿用上次结果**，避免规则被清空
5. 输出**纯 IPv4**（GitHub 的 IPv6 段国内不可达，刻意屏蔽 AAAA）

零依赖：仅需 POSIX sh + `curl`。

## 使用

```bash
sh rebind.sh [输出文件]   # 默认输出 ./hosts
```

域名清单维护在同目录 `domains.txt`（每行一个域名，`#` 为注释）；文件缺失时自动回退内置 GitHub 族。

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

## CI

`.github/workflows/main.yml` 每小时运行一次，结果写入 `hosts` 并自动提交。
注意：CI 跑在境外 VM，**其产物仅作展示/参考**，国内生效请以本机 `sh rebind.sh` 的输出为准。

## 已知边界

- 固定 IP 能消掉「命中被拦 IP」这半壁问题，成功率明显提升；
- 但 GFW 拦截存在**时间窗口**，全拦时段即便固定 IP 也连不通。
  需要接近 100% 稳定时，把 GitHub 域名族走**代理分流**（Clash / OpenClash / PassWall）。

## License

MIT. See [LICENSE](LICENSE).