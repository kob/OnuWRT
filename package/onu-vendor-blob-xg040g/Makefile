include $(TOPDIR)/rules.mk

PKG_NAME:=onu-vendor-blob-xg040g
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk
CheckDependencies :=

define Package/onu-vendor-blob-xg040g
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU model - XG-040G (GPIO38 TX enable)
  DEPENDS:=+onu-vendor-blob-common
  PROVIDES:=onu-vendor-blob
  PKGARCH:=all
endef

define Build/Compile
endef

define Package/onu-vendor-blob-xg040g/install
	$(INSTALL_DIR) $(1)/opt/vendor/6.6
	$(INSTALL_BIN) ./files/opt/vendor/6.6/gpio_model.sh $(1)/opt/vendor/6.6/gpio_model.sh
endef

$(eval $(call BuildPackage,onu-vendor-blob-xg040g))
