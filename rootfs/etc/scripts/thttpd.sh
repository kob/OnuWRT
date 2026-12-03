#!/bin/sh
# [移植 2026-09-18] cfgmgr 内部会 system() 调用本脚本 —— 这里做成 no-op 空壳。
#
# 为什么留空壳而不是让它保持「文件不存在」：
#   cfgmgr 是二进制（无源码），文件缺失时它可能走另一条兜底分支（例如直接 fork
#   /webs/thttpd），反而更难预期。留一个 exit 0 的空壳最可控。
#
# 原脚本: 拉起原厂 web 服务 `/webs/thttpd -dd /webs`（监听 80）。
#   -> 本固件 Web 由 imm 的 uhttpd + LuCI 提供，原厂 thttpd 会把 80 抢走
#      导致「过一会儿 LuCI 打不开」。另外 /webs 目录在本固件根本不存在，
#      让它起来也只会是坏页面。
exit 0
