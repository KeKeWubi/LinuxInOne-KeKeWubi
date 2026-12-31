# 随包自带的第三方组件

可可五笔 Linux 版是「自带内核」的分发方式：Rime 内核与它的插件都静态编译进
`ibus-engine-keke`，只有 opencc 是一份同目录的共享库。这样做是为了让同一份
二进制在 Debian、Ubuntu、Fedora、Arch 上行为一致，不受发行版版本差异影响。

| 组件 | 版本 | 许可证 | 位置 |
| --- | --- | --- | --- |
| librime | 1.16.0（commit a251145） | BSD-3-Clause | 静态链接进引擎 |
| librime-lua | commit 68f9c36 | BSD-3-Clause | 静态链接进引擎 |
| Lua | 5.4.8 | MIT | 静态链接进引擎（in-tree） |
| glog | 0.6.0 | Apache-2.0 | 静态链接进引擎 |
| opencc | 编译时所用发行版版本（soname 1.1） | Apache-2.0 | `/usr/lib/keke-wubi/libopencc.so.1.1` |

引擎带 `$ORIGIN` 的 RPATH，优先从自己所在的 `/usr/lib/keke-wubi/` 加载 opencc，
因此系统里装没装 opencc、装的是 1.1 还是 1.2，都不影响引擎启动。

需要简繁转换（方案里写 `simplifier`）的用户，仍然要自己装发行版的 opencc 数据
（Debian/Ubuntu 是 `opencc`，Fedora 是 `opencc`），并在方案里把 `opencc_config`
指到绝对路径；可可五笔自己的三套五笔方案不用这个功能。
