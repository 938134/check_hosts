> **⚠️ 本项目已迁移至 [938134/anchor](https://github.com/938134/anchor)**（版本从 `0.1.0` 起，改为单文件 `.run` 自解压安装器）。本仓库已归档，仅作历史留存，不再维护。

# Anchor / 锚定（已归档，见上方迁移说明）

**境内出口 SNI 实测 + 国内段优先，把可达 IP 锚定进 hosts**：在**境内出口网络**（软路由 / iStoreOS / PVE / 任意境内 Linux）上，
对 GFW SNI 层拦截的域名（GitHub 域名族、TMDB、Telegram、微信、豆瓣等）做 DoH 取池 + 真实
HTTPS 握手，按**国内实测稳定段**优先选 IP，产出**国内可用**的 DNS rebind 规则（`<IPv4> <FQDN>`）。

包本身**不依赖 AdGuard Home**：默认输出 `/usr/share/anchor/hosts`，怎么用由外部决定。

## 为什么必须"境内跑"，不能靠境外 CI

境外（GitHub Actions）到 GitHub 全通、能拿到完整候选池；但**哪个 IP 国内可用，境外判不出来**——
同一个 IP 境外通、国内可能被 GFW 拦。境外 CI 只会回落全局最佳，产出的是**国内不可用的境外段 IP**：
实测它自动提交过 `github.com→140.82.121.3`、`raw.githubusercontent.com→185.199.110.133`，
这些段国内 SNI 全拦。**所以本项目已移除探测型 CI，hosts 一律由境内出口网络生成，不入库。**
现存的 `build-ipk` 工作流**只负责编译打包，不生成 hosts**（详见「发布形态」）。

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
sh rebind.sh [输出文件]   # 默认输出 /usr/share/anchor/hosts
```

域名清单维护在同目录 `domains.txt`（每行一个域名，`#` 为注释）；缺失时自动回退内置 GitHub 族。
可调环境变量：`SCORES`（每 IP 连测次数，默认 3）、`TM`（单次握手超时秒，默认 8）。

实时日志：运行时逐行写 `/tmp/anchor.log`，状态写 `/tmp/anchor.status`
（`running <done> <total>` / `done <ok> <total>`），可用 `ANCHOR_LOG` / `ANCHOR_STATUS` 覆盖。

## 发布形态：iStoreOS / OpenWrt 包（apk / ipk）

仓库带两个 `PKGARCH=all` 纯 shell 包，**GitHub Actions 自动编译**：
`.github/workflows/build-ipk.yml` 用官方 `openwrt/gh-action-sdk`（`ARCH=x86_64-openwrt-25.12`），
打 `v*` tag 时自动把两个本体包附加到 **GitHub Release**。CI 只编译打包，**不生成 hosts**。

> 包格式：**OpenWrt 25.12 起包管理器由 opkg 切到 apk**（`apk -U add` 安装）；
> 24.10 及更早为 `.ipk`（`opkg install`，24.10 已于 2026-09 EOL）。本仓库按 25.12（apk）出包。

| 包 | 作用 |
|---|---|
| `anchor` | 探测脚本 `/usr/bin/anchor`、init `/etc/init.d/anchor`、UCI `/etc/config/anchor`；依赖仅 `curl` |
| `luci-app-anchor` | LuCI 网页入口（Services ▸ Anchor · 锚定）：域名列表、运行周期、立即运行 + 实时日志；依赖 `+luci-base +anchor` |

UCI 只暴露两项：`schedule`（`6h` / `12h` / `daily` / `weekly` / `manual`）与 `domains` list。
其余均为脚本内置默认逻辑：优先国内段、写 hosts 文件、无可达 IP 沿用上次、`scores=3`、`timeout=8s`、
输出 `/usr/share/anchor/hosts`。

安装（25.12 软路由上）：

```bash
apk -U add curl
# 从 GitHub Release 下载 anchor-<ver>-r1.apk 与 luci-app-anchor-<ver>-r1.apk 后:
apk -U add anchor-*.apk luci-app-anchor-*.apk
# 浏览器打开 http://10.10.10.1 → Services ▸ Anchor · 锚定
/etc/init.d/anchor run   # 命令行等价操作(装包时已后台跑过一次)
```

**从旧版 `check-hosts` / `luci-app-check-hosts` 迁移**：包名已改，`apk` 不会自动替换旧包，需先卸载并迁移配置：

```bash
cp /etc/config/check_hosts /etc/config/anchor
sed -i 's/check_hosts/anchor/g; s/check-hosts/anchor/g' /etc/config/anchor
mkdir -p /usr/share/anchor
[ -f /usr/share/check-hosts/hosts ] && cp /usr/share/check-hosts/hosts /usr/share/anchor/hosts
apk del check-hosts luci-app-check-hosts
apk -U add anchor-*.apk luci-app-anchor-*.apk
/etc/init.d/rpcd restart && /etc/init.d/uhttpd restart
```

`rebind.sh` 裸脚本继续保留，供 PVE / 其他 Linux / 需要看细节的人使用。

## 可选：喂给 AdGuard Home（包本身不碰 ADG）

若希望把产物接入 ADG，在**外部**做即可，例如：

```bash
cp /usr/share/anchor/hosts /etc/AdGuardHome/dns_rebind_hosts.txt
/etc/init.d/adguardhome restart
```

> ⚠️ 不要用 ADG 的「外部 rebind 列表 URL」指向 `raw.githubusercontent.com` —— 该域 SNI 全被拦，
> ADG 自己也拉不到。本地生成 + 本地文件落地才是闭环。

## 已知边界

- 国内段优先能消掉「命中被拦 IP」这半壁问题，成功率明显提升；
- 但 GFW 拦截存在**时间窗口**，全拦时段即便国内段也连不通。
  需要接近 100% 稳定时，把 GitHub 域名族走**代理分流**（Clash / OpenClash / PassWall）。

## License

MIT. See [LICENSE](LICENSE).
