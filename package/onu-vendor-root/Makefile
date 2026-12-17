include $(TOPDIR)/rules.mk

PKG_NAME:=onu-vendor-root
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=Proprietary

include $(INCLUDE_DIR)/package.mk

define Package/onu-vendor-root
  SECTION:=onu
  CATEGORY:=ONU
  TITLE:=Factory 30.1 userland tree for XG-040G chroot (/vendorroot)
  DEPENDS:=@TARGET_armsr_armv8
endef

define Package/onu-vendor-root/description
  Complete original factory userland (bin scripts, ko, glibc .so, web JS)
  installed under /vendorroot as the chroot root. Host rootfs is untouched.
  Runtime /var /tmp /fhconf /fhdata /fhbak are bind-mounted, not included.
endef

define Build/Compile
endef

define Package/onu-vendor-root/install
	$(INSTALL_DIR) $(1)/vendorroot
	$(CP) ./files/. $(1)/vendorroot/
endef

$(eval $(call BuildPackage,onu-vendor-root))
