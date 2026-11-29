include $(TOPDIR)/rules.mk

PKG_NAME:=onu-mcast
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/onu-mcast
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU multicast / IPTV helpers
  DEPENDS:=+onu-vendor-blob
endef

define Package/onu-mcast/description
  onu-mcast-hw hardware fwd entry copier, igmpproxy binary and config.
endef

define Build/Compile
endef

define Package/onu-mcast/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/onu-mcast-hw $(1)/usr/bin/
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/igmpproxy $(1)/usr/sbin/
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_DATA) ./files/etc/config/igmpproxy $(1)/etc/config/
endef

$(eval $(call BuildPackage,onu-mcast))
