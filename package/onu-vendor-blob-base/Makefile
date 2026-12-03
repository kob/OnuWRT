include $(TOPDIR)/rules.mk

PKG_NAME:=onu-vendor-blob-base
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk
CheckDependencies :=

define Package/onu-vendor-blob-base
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU vendor blob - base rootfs payload from input source
  DEPENDS:=
  PKGARCH:=all
endef

define Package/onu-vendor-blob-base/description
  Complete root_onu payload not covered by the ONU self-developed/blob packages.
  Generated mechanically from the input source; the input tree is never used
  directly as the squashfs source.
endef

define Build/Compile
endef

define Package/onu-vendor-blob-base/install
	$(INSTALL_DIR) $(1)
	$(CP) ./files/. $(1)/
endef

$(eval $(call BuildPackage,onu-vendor-blob-base))
