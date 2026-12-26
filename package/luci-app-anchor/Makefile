include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-anchor
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=938134 <938134@users.noreply.github.com>

include $(INCLUDE_DIR)/package.mk

# 纯 files 包(无源码):必须置空 Build/Compile
define Build/Compile
endef

define Package/luci-app-anchor
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Anchor (锚定) - LuCI web UI
  URL:=https://github.com/938134/check_hosts
  DEPENDS:=+luci-base +anchor
  PKGARCH:=all
endef

define Package/luci-app-anchor/description
	Web UI for anchor: domain list (one per line), run schedule and
	live streaming probe log. Uses the package-owned output directory and
	has no dependency on AdGuard Home.
endef

define Package/luci-app-anchor/install
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./files/usr/share/luci/menu.d/luci-app-anchor.json $(1)/usr/share/luci/menu.d/luci-app-anchor.json
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/luci-app-anchor.json $(1)/usr/share/rpcd/acl.d/luci-app-anchor.json
	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_BIN) ./files/www/cgi-bin/anchor $(1)/www/cgi-bin/anchor
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/anchor
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/anchor/status.js $(1)/www/luci-static/resources/view/anchor/status.js
endef

$(eval $(call BuildPackage,luci-app-anchor))
