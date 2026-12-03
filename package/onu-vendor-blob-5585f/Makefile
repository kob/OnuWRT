include $(TOPDIR)/rules.mk

PKG_NAME:=onu-vendor-blob-5585f
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk
CheckDependencies :=

define Package/onu-vendor-blob-5585f
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU model - 5855F (shares common, no model GPIO)
  DEPENDS:=+onu-vendor-blob-common
  PROVIDES:=onu-vendor-blob
  CONFLICTS:=onu-vendor-blob-xg040g
  PKGARCH:=all
endef

define Build/Compile
endef

define Package/onu-vendor-blob-5585f/install
	$(INSTALL_DIR) $(1)/opt/vendor/6.6
	$(INSTALL_BIN) ./files/opt/vendor/6.6/gpio_model.sh $(1)/opt/vendor/6.6/gpio_model.sh
endef

$(eval $(call BuildPackage,onu-vendor-blob-5585f))
