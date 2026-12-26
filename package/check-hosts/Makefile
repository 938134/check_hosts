include $(TOPDIR)/rules.mk

PKG_NAME:=check-hosts
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=938134 <938134@users.noreply.github.com>

include $(INCLUDE_DIR)/package.mk

# 纯 files 包(无源码):必须置空,否则默认 Build/Compile 会在无 Makefile 的
# PKG_BUILD_DIR 里跑 make 而报错(实测 CI 中 compile 0.2s 即失败)
define Build/Compile
endef

define Package/check-hosts
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Anchor (锚定) - CN-reachable hosts via SNI probe (check-hosts)
  URL:=https://github.com/938134/check_hosts
  DEPENDS:=+curl
  PKGARCH:=all
endef

define Package/check-hosts/description
	Probes SNI-blocked domains (GitHub family, TMDB, Telegram, WeChat, etc.)
	from the local (CN) egress, prefers CN-stable IP segments and writes
	DNS rebind rules (<IPv4> <FQDN>) to /usr/share/check-hosts/hosts.

	Must run on a CN egress: overseas CI cannot decide which IP is
	reachable inside CN and only yields unusable segments.

	No dependency on AdGuard Home. Configurable via UCI
	/etc/config/check_hosts (domains list and schedule). A cron entry is
	installed on package install and removed on uninstall.
endef

define Package/check-hosts/conffiles
/etc/config/check_hosts
endef

define Package/check-hosts/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/check-hosts $(1)/usr/bin/check-hosts
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/check_hosts $(1)/etc/init.d/check_hosts
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_DATA) ./files/etc/config/check_hosts $(1)/etc/config/check_hosts
endef

$(eval $(call BuildPackage,check-hosts))
