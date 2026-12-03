# onuwrt-arm64-sdk 完整构建（一个过程，三步顺序执行）
#   make / make all   STEP1 编译 -> STEP2 整合打包 rootfs -> STEP3 内核+rootfs 打包
#   make step1        只编译 arm64 内核(kmod)及 rootfs 基座
#   make step2        只整合 rootfs 并重新打包
#   make step3        只把内核和 rootfs 打包成镜像
IMG_DIR := $(dir $(lastword $(MAKEFILE_LIST)))

.PHONY: all step1 step2 step3 image rootfs kernel dtb clean

all:
	bash $(IMG_DIR)build.sh all

step1:
	bash $(IMG_DIR)build.sh 1

step2:
	bash $(IMG_DIR)build.sh 2

step3:
	bash $(IMG_DIR)build.sh 3

# 兼容旧调用
image: step3
rootfs: step2
kernel:
	bash $(IMG_DIR)build-kernel.sh

dtb:
	python3 $(IMG_DIR)make_dtb_40m.py

clean:
	rm -f $(IMG_DIR)rootfs.sqfs $(IMG_DIR)kernel.bin $(IMG_DIR)onu-mainimg-40m.bin
