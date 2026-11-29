include $(TOPDIR)/rules.mk

PKG_NAME:=onu-vendor-blob-common
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk
# Prebuilt vendor blobs: libs resolved at runtime via LD_LIBRARY_PATH_V6OFF;
# OpenWrt NEEDED scan produces false positives (libc.so/libm.so.6 etc).
CheckDependencies :=

define Package/onu-vendor-blob-common
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=ONU vendor blob - common (shared by all models)
  DEPENDS:=
  PKGARCH:=all
endef

define Build/Compile
endef

define Package/onu-vendor-blob-common/install
	$(INSTALL_DIR) $(1)/fhrom/bin
	$(CP) ./files/fhrom/bin/* $(1)/fhrom/bin/
	$(INSTALL_DIR) $(1)/etc/lddla
	$(CP) ./files/etc/lddla/* $(1)/etc/lddla/
	$(INSTALL_DIR) $(1)/lib/modules
	$(CP) ./files/lib/modules/* $(1)/lib/modules/
	$(INSTALL_DIR) $(1)/opt/vendor/6.6
	$(CP) ./files/opt/vendor/6.6/lib $(1)/opt/vendor/6.6/
	$(CP) ./files/opt/vendor/6.6/rcS $(1)/opt/vendor/6.6/
	$(CP) ./files/opt/vendor/6.6/bosa $(1)/opt/vendor/6.6/
	$(INSTALL_DIR) $(1)/boot
	$(CP) ./files/boot/*.dtb $(1)/boot/
	$(INSTALL_DIR) $(1)/etc
	$(CP) ./files/etc/board.json $(1)/etc/
	# device_info 由 base-files 提供（原重复行已删，防 clash）
	$(INSTALL_DIR) $(1)/fhrom/fhconf/device_info
	$(CP) ./files/fhrom/fhconf/device_info/hwcfg $(1)/fhrom/fhconf/device_info/
endef

$(eval $(call BuildPackage,onu-vendor-blob-common))
