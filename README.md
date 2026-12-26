# check-hosts

**境内出口探测 + 国内段优先**：在**境内出口网络**（软路由 / iStoreOS / PVE / 任意境内 Linux）上，
对 GFW SNI 层拦截的域名（GitHub 域名族、TMDB、Telegram、微信、豆瓣等）做 DoH 取池 + 真实
HTTPS 握手，按**国内实测稳定段**优先选 IP，产出**国内可用**的 DNS rebind 规则（`<IPv4> <FQDN>`），
供 **AdGuard Home** 或任意 hosts 机制使用。

## 为什么必须"境内跑"，不能靠境外 CI

境外（GitHub Actions）到 GitHub 全通、能拿到完整候选池；但**哪个 IP 国内可用，境外判不出来**——
同一个 IP 境外通、国内可能被 GFW 拦。境外 CI 只会回落全局最佳，产出的是**国内不可用的境外段 IP**：
实测它自动提交过 `github.com→140.82.121.3`、`raw.githubusercontent.com→185.199.110.133`，
这些段国内 SNI 全拦。**所以本项目已移除 GitHub CI，hosts 一律由境内出口网络生成，不入库。**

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

**维护国内段（重要）**：白名单在 `rebind.sh` 顶部 `CN_PREFIXES`。更新方法——在本地出口网络实测，
确认新段可达就加、确认失效就移除。`185.199.x`（raw 域所在段）国内 SNI 全拦，刻意不纳入。
另有 `cn_for_domain()`：对已知域名直接补测固定国内段（如 `github.com→20.205.243.166`），
保证境外池无国内段命中时仍有国内候选。

## 本地/裸机运行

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

## 发布形态：iStoreOS / OpenWrt 包（apk / ipk）

仓库带 `package/check-hosts`（OpenWrt 包，`PKGARCH=all` 纯 shell），**GitHub Actions 自动编译**：
`.github/workflows/build-ipk.yml` 用官方 `openwrt/gh-action-sdk` SDK 容器出包（`ARCH=x86_64-openwrt-25.12`），
打 `v*` tag 时自动附加到 **GitHub Release**。CI 只负责打包，**不生成 hosts**（境内出口才可判国内可达性）。

> 包格式：**OpenWrt 25.12 起包管理器由 opkg 切到 apk**，产物为 `.apk`（`apk -U add` 安装）；
> 24.10 及更早为 `.ipk`（`opkg install`，24.10 已于 2026-09 EOL）。本仓库按 25.12（apk）出包。

包内置：`/etc/config/check_hosts`（UCI：域名/输出/次数/超时/cron/ADG 集成）、
`/etc/init.d/check_hosts`（装好注册 crontab + 立即探测一次）、`/usr/bin/check-hosts`（探测脚本）。
依赖仅 `curl`（awk/sed/tr/sort/date 等走 busybox）。`PKGARCH=all`（noarch），同一包通用于
`x86_64` / `aarch64_cortex-a53` / `mipsel_24kc` 等全架构。

安装（25.12 软路由上）：

```bash
apk -U add curl
# 从 GitHub Release 下载 check-hosts_<ver>-1_all.apk 后:
apk -U add check-hosts_*.apk
uci show check_hosts        # 查看默认配置,可按需改
/etc/init.d/check_hosts run # 立即手动跑一次(装包时已自动跑过)
```

`rebind.sh` 裸脚本继续保留，供 PVE / 其他 Linux / 需要看细节的人使用。

## 已知边界

- 国内段优先能消掉「命中被拦 IP」这半壁问题，成功率明显提升；
- 但 GFW 拦截存在**时间窗口**，全拦时段即便国内段也连不通。
  需要接近 100% 稳定时，把 GitHub 域名族走**代理分流**（Clash / OpenClash / PassWall）。

## License

MIT. See [LICENSE](LICENSE).
