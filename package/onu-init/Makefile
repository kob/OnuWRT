include $(TOPDIR)/rules.mk

PKG_NAME:=onu-init
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/onu-init
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU boot chain (init.d + rc.d)
  DEPENDS:=+onu-vendor-blob
  PKGARCH:=all
endef

define Package/onu-init/description
  ONU startup services: vendor boot/apps, pon-mac, pon-mode, sysmgr,
  lan-watch, pon-chain, mcast, version, cfgbak.
endef

define Build/Compile
endef

define Package/onu-init/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(CP) ./files/etc/init.d/* $(1)/etc/init.d/
	chmod 755 $(1)/etc/init.d/*
	$(INSTALL_DIR) $(1)/etc/rc.d
	$(CP) ./files/etc/rc.d/* $(1)/etc/rc.d/
	$(INSTALL_DIR) $(1)/etc/config
	$(CP) ./files/etc/config/* $(1)/etc/config/
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/onu-los-recoverd $(1)/usr/bin/
	$(INSTALL_DIR) $(1)/usr/share/onu
	$(CP) ./files/usr/share/onu/reserve-seed $(1)/usr/share/onu/
endef

$(eval $(call BuildPackage,onu-init))
