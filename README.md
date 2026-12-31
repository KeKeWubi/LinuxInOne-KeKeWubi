# 可可五笔 Linux 版（IBus）

五笔用户的 Rime 定制发行版，Linux 上的「装完就能打字」版本。
仓库基于 [rime/ibus-rime](https://github.com/rime/ibus-rime) 改造，做法与
[WinInOne-KeKeWubi](https://github.com/KeKeWubi/WinInOne-KeKeWubi)、
[MacInOne-KeKeWuBi](https://github.com/KeKeWuBi/MacInOne-KeKeWuBi) 一致：
**内核、方案、词库、图标全在一个包里**，不依赖发行版的 `librime` / `rime-data`。

- 方案：86 五笔、98 五笔、新世纪五笔（另带 z 引导临时拼音）
- 词库：约 24 万条，与 Windows / macOS 版同一提交（见 `data/keke/SOURCE`）
- 自带 `librime 1.16.0` + `librime-lua` + 内置 lua 5.4.8（全部静态进引擎）：
  分号临时英文、左右 Shift 双模式、`` ` `` 引导生僻字、字表过滤开箱即用
- opencc 也随包自带一份（引擎走 `$ORIGIN` 加载），Fedora 的 opencc 早已是 soname 1.2，
  不这样同一份二进制跨不过发行版；说明见 `package/THIRD-PARTY.md`
- 三种包：deb（Debian/Ubuntu）、rpm（Fedora/RHEL/openSUSE）、tar.gz（其它）
- x86_64 与 arm64 两个架构
- 用户目录沿用 ibus 生态的 `~/.config/ibus/rime`（可用 `KEKE_WUBI_USER_DATA_DIR` 改）

## 下载

预览构建（nightly，滚动更新，amd64 与 arm64 各三个包）：

<https://github.com/KeKeWubi/LinuxInOne-KeKeWubi/releases/tag/nightly>

## 安装

按系统挑一种：

```bash
# Debian / Ubuntu
sudo apt install ./keke-wubi_<版本>_<架构>.deb

# Fedora / RHEL / openSUSE
sudo dnf install ./keke-wubi-<版本>-<修订>.<架构>.rpm

# 其它发行版（Arch、Gentoo、容器镜像…）
tar xzf keke-wubi-<版本>-<架构>.tar.gz && cd keke-wubi-<版本>-<架构>
sudo ./install.sh
```

然后把输入源加进来，一键搞定：

```bash
keke-wubi-add-input-source          # 加进 GNOME 输入源并排第一，之后问你要不要重启 ibus
keke-wubi-add-input-source --remove # 想撤掉就带 --remove
```

非 GNOME 桌面（KDE 等）请在各自设置里手动添加「汉语（可可五笔）」，再：

```bash
ibus restart     # 不行就注销重登
```

敲 `ssgt` 应该直接出「可可五笔」。

支持 Ubuntu 22.04 / 24.04、Debian 12 / 13、Fedora 39+ 及同代衍生版（glibc ≥ 2.35）。
Ubuntu 20.04 及更早（glibc 2.31）跑不了，需要单独编译。

## 已知限制

- 包里的引擎按 ibus 1.5.26 的头文件编译（为了一个包通吃上面那一整片系统）。
  ibus 1.5.32 起才有的「预编辑属性提示」和 1.5.27 起的「多输入框焦点区分」
  在这份二进制里是关闭的：表现与老版 ibus-rime 一致（候选窗浮在光标旁），
  不影响输入。等基线提到 24.04 以上时可以再打开。
- 只提供 IBus 引擎。KDE 等默认 fcitx5 的桌面请用 fcitx5-rime 搭配同一套配置。
- 用户目录与官方 ibus-rime 共用 `~/.config/ibus/rime`。两个都装时只是共用自造词
  与部署缓存，候选由各自的数据目录决定；切换时可能互相触发一次重新部署。
  想彻底隔离：`export KEKE_WUBI_USER_DATA_DIR=~/.config/keke-wubi`。

## 配置

| 内容 | 位置 |
| --- | --- |
| 用户配置、用户词库、编译产物 | `~/.config/ibus/rime` |
| 随包方案与词库（只读） | `/usr/share/keke-wubi/rime-data` |
| 前端显示设置 | `~/.config/ibus/rime/keke_rime.yaml` |
| 方案清单、键位、候选数 | `~/.config/ibus/rime/default.custom.yaml` |

改完配置后在输入法状态栏的「部署」上点一下，或者：

```bash
/usr/lib/keke-wubi/ibus-engine-keke --build
```

`--build` 会直接把随包方案编译进用户目录，不需要图形界面，适合远程机器和排错。

## 卸载

```bash
sudo apt remove keke-wubi          # 或 sudo dnf remove keke-wubi / sudo ./uninstall.sh
rm -rf ~/.config/ibus/rime         # 想连用户词库一起清掉再执行这句（与 ibus-rime 共用，慎删）
```

## 与其他输入法的关系

- **官方 ibus-rime**：可以共存。引擎名（`keke` / `rime`）、总线名、数据目录都不同，
  只是共用用户目录（见上文「已知限制」）。
- **fcitx5**：本包只提供 IBus 引擎。请改用 fcitx5-rime，并把
  `/usr/share/keke-wubi/rime-data` 里的文件拷进 fcitx5 的用户目录（同一套配置，只换前端）。

## 排错

- 装完列表里没有「可可五笔」：`ibus write-cache --system && ibus restart`，
  再 `ibus list-engine | grep keke` 确认。
- 能切过去但不出字：`ibus-engine-keke --build` 看部署日志，日志在
  `/tmp/rime.keke.*`；用户目录下的 `build/` 里应该有 `keke_wubi_86.table.bin` 等产物。
- 生僻字反引号不出字：多半是 `lua/keke_fuzzy_z_*.idx` 与词库字节不匹配
  （换行被转换过），重新 `tools/keke-sync.sh` 后重编。
- 方案里写了 `simplifier` / 简繁转换却报 opencc 错误：转换数据不在包里，
  要自己装发行版的 opencc 数据，并把 `opencc_config` 写成绝对路径
  （引擎本身用的 opencc 库随包自带，见 `package/THIRD-PARTY.md`）。

## 开发与构建

```bash
# 依赖（Ubuntu 22.04；lua 与 glog 都不用装，脚本自己编）
sudo apt install build-essential cmake ninja-build pkg-config curl xz-utils rpm \
  libibus-1.0-dev libnotify-dev libglib2.0-dev \
  libboost1.74-dev libboost-regex1.74-dev libsnappy-dev \
  libleveldb-dev libmarisa-dev libyaml-cpp-dev libopencc-dev

./package/build-librime.sh                     # 编自带 librime（静态、内置 lua）到 /opt/keke-deps
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
  -DRime_INCLUDE_DIR=/opt/keke-deps/include \
  -DRime_LIBRARIES=/opt/keke-deps/lib/librime.a \
  -DKEKE_EXTRA_LIBS="$(cat /opt/keke-deps/keke-extra-libs)"
cmake --build build

./package/build-deb.sh build       # 三种包都打，产物在 dist/
./package/build-rpm.sh build
./package/build-tarball.sh build
```

三种包用的是同一份安装树（`package/make-stage.sh` 生成），CI 会断言 deb 与
tar.gz 的文件清单逐条一致。

## 目录

```
rime_main.c / rime_engine.c …   引擎外壳（相对上游只改品牌、用户目录、--build）
rime.xml.in                     IBus 组件描述（引擎名 keke、显示名「可可五笔」）
data/shared/                    prelude 基础配置 + 可可基础配置 + IBus 前端配置
data/keke/                      可可配置快照（方案/词库/lua/img），按 SOURCE 锁定提交
tools/keke-sync.sh              按锁定提交重新同步 data/keke
tools/keke-bundle.sh            拼装随包数据目录并自检
package/make-stage.sh           生成三种包共用的安装树（含自检）
package/build-librime.sh        编自带 librime（静态）与内置 lua
package/build-deb.sh            打 deb
package/build-rpm.sh            打 rpm
package/build-tarball.sh        打 tar.gz
package/keke-wubi-add-input-source   一键加/撤 GNOME 输入源
package/tarball/install.sh / uninstall.sh   tar.gz 的装/卸脚本
package/rpm/keke-wubi.spec.in   rpm spec 模板
.github/workflows/build.yml     CI：双架构 → 三包 → 三个发行版验装 → nightly
```

## 许可

引擎外壳 GPL-3.0-or-later（上游 ibus-rime）；可可配置 MIT；prelude LGPL-3.0-or-later；
内置 lua 5.4.8 MIT。逐项说明见 `package/debian/copyright`。
