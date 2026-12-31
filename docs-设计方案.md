# 可可五笔 Linux 版（IBus）设计方案

> 基线：[rime/ibus-rime](https://github.com/rime/ibus-rime) v1.6.1（1.6.1 / 2026-05-25 之后无新提交）
> 参照：[WinInOne-KeKeWubi](https://github.com/KeKeWubi/WinInOne-KeKeWubi)、[MacInOne-KeKeWuBi](https://github.com/KeKeWuBi/MacInOne-KeKeWuBi)
> 仓库：<https://github.com/KeKeWubi/LinuxInOne-KeKeWubi>（已建、已推、CI 全绿）
> 状态：**amd64 / arm64 的 deb、rpm、tar.gz 六个包已经通过 CI 打出并发布到 `nightly` 预发行**；装包 → 真部署 → 四套方案编进用户目录，全线打通。正式第一版等你拍板。
> 你的四个决定（三包格式 / 接受自带内核 / 用户目录随大流 / 要脚本 + 要 arm64）已落进代码

---

## 1. 要做成什么样

一个 deb，装完就能在 Ubuntu 22.04 / 24.04、Debian 12 / 13 上打五笔，不折腾：

- 三套方案（86 / 98 / 新世纪）+ z 引导临时拼音，和 Win / Mac 版同一批配置、同一个提交。
- lua 功能开箱即用：分号临时英文、左右 Shift、`` ` `` 引导生僻字、字表过滤。
- 不依赖发行版的 `librime`、`rime-data`；官方 `ibus-rime` 可以同时装着不打架。
- 三种包：deb、rpm、tar.gz，内容逐字节一致；x86_64 与 arm64 都出。
- 用户目录随大流用 `~/.config/ibus/rime`（与官方 ibus-rime 共用），老用户的 Rime 配置直接生效。

和 Win / Mac 版保持一致的三条硬规矩：

| 规矩 | Windows | macOS | Linux |
| --- | --- | --- | --- |
| 自带内核，不靠系统装 Rime | `get-rime.ps1` 取 librime 预编译包 | 锁 1.16.0 / `a251145` 通用包 | **源码编译静态 librime 1.16.0 / `a251145`** |
| 配置仓库快照 + 锁定提交 | `keke-data.lock` | `data/keke/SOURCE` | `keke-data.lock` + `data/keke/SOURCE` |
| 打包含自检 + nightly 单 tag | NSIS 自检 | CI 包内自检 | CI 包内自检 + 装包真部署 |

---

## 2. 关键技术决策

### 2.1 自带 librime，静态链接进引擎

**为什么不能靠发行版的 `librime`：**

- 版本跨度大到没法写 `Depends`：Ubuntu 22.04 是 `1.7.3`、24.04 是 `1.10.0`、Debian 12 是 `1.8.5`、Debian 13 是 `1.13.1/1.18.0`。
- 更要紧的是 lua：Debian/Ubuntu 把 lua 插件单独打成 `librime-plugin-lua`，而外部插件要发行版编译时开了 `ENABLE_EXTERNAL_PLUGINS` 才能加载，这个开关并不可靠。可可方案重度依赖 `lua_processor@*` / `lua_translator@*` / `lua_filter@*`，插件不生效等于输入法废掉一半。

**做法：**

```
librime 1.16.0 (BUILD_SHARED_LIBS=OFF) + librime-lua 68f9c36 合并进静态库
  → /opt/keke-deps/lib/librime.a
引擎链接：librime.a + boost_regex.a + glog.a + libleveldb.a + libmarisa.a + libyaml-cpp.a
          + libopencc.so（动态）+ liblua5.4.so（动态）+ libibus + libnotify + libglib
```

- 为什么是 1.16.0 而不是 master 的 1.19.1：1.19 要求 cmake ≥ 3.25 和 boost 1.92（纯头文件），与 Mac 版锁定的 1.16.0 一致性更好；jammy 的 boost 1.74 恰好满足 1.16 的最低要求（1.74）。librime 的 GitHub Releases 只有 macOS 与 Windows 资产，**没有 Linux 包**，所以 Linux 必须自己编。
- opencc 为什么动态：`libopencc-dev` 只有 `.so` 没有 `.a`（实测 `dpkg-deb -c`），静态还得自带 `.ocd2` 词表。可可配置里没有任何 `simplifier`/`opencc` 引用，opencc 只在 `librime.a` 里有符号引用，留着动态即可。
- lua 为什么改成内置静态：各发行版 liblua 的 soname 不一样（Debian/Ubuntu 是 `liblua5.4.so.0`，Fedora 是 `liblua-5.4.so.0`）。留动态依赖，同一份二进制就跨不了 rpm / tar.gz。做法是下载 lua 5.4.8 源码塞进插件的 `thirdparty/lua5.4/`（插件 CMake 检测到这个目录就走 in-tree 编译），删掉 `lua.c`/`luac.c` 避免和引擎的 `main` 撞符号，于是 lua 也进了 `librime.a`。CI 用 `nm -u librime.a | grep ' U lua_'` 断言没有残留 lua 动态符号。

**代价与责任**：deb 约 15–20MB（12MB 是词库），运行时不再跟随发行版的安全更新 —— 内核与 lua 插件的安全修复由我们随包更新。这是 Win / Mac 版已经在承担的同一种责任。

### 2.2 ibus 版本：一个包通吃，缺的接口编译期降级

上游 1.6.1 用了较新的 ibus 接口，而目标系统的 ibus 版本差得很远（实测各发行版 dev 包头文件）：

| 系统 | ibus | `focus_in_id/focus_out_id`（1.5.27+） | `ibus_attr_hint_new` / `IBUS_ATTR_PREEDIT_*`（1.5.32+） |
| --- | --- | --- | --- |
| Ubuntu 22.04 | 1.5.26 | ✗ | ✗ |
| Ubuntu 24.04 | 1.5.29 | ✓ | ✗ |
| Debian 12 | 1.5.27 | ✓ | ✗ |
| Debian 13 | 1.5.32 | ✓ | ✓ |

若照上游原样编译，**基线只能是 Debian 13/1.5.32**，那就意味着 22.04/24.04/12 全都装不上 —— 不可接受。

**方案**：编译基线取最老的 1.5.26（也正好让 glibc 基线锁在 2.35），缺失接口用 `IBUS_CHECK_VERSION` 编译期关掉，行为退回老版 ibus-rime：

- `has-focus-id` 属性只在 1.5.27+ 传（老版会走普通 `FocusIn/FocusOut`，`focus_out` 里「丢弃未上屏编码」的逻辑照样生效）。
- 预编辑属性提示（inline 预编辑的整段/前后缀/选区着色）在 1.5.32+ 才启用；否则预编辑与老版一样浮在光标旁。
- 结构体偏移为什么必须按最老的编译：`IBusEngineClass` 是运行时父类结构体，用新头文件编译的二进制跑到老 `libibus` 上会错位。宁可少两个新特性，也不能崩。

### 2.3 数据合成：把补丁写进本体，不用 `default.custom.yaml`

与 Win / Mac 版同一个坑：`*.custom.yaml` 会整份覆盖被补丁文件，用户目录里一旦自动生成空的 `default.custom.yaml`，`schema_list`、快捷键、候选数就全没了。所以：

- `data/shared/default.yaml` = prelude 的 `default.yaml` + 可可补丁**合成本体**（`schema_list` 四方案、`menu/page_size`、`key_bindings:/rotate_candidate_with_tab`、`punctuation:/full_shape`、`switches`）。
- 只带 prelude 真正用到的 4 份：`default/key_bindings/punctuation/symbols`（`rime-prelude` 仓库就这几个 yaml）。`essay.txt`、`pinyin.yaml`、`zhuyin.yaml` 在 Windows 版已判定是死文件，不带。
- `data/shared/keke_rime.yaml` = IBus 前端样式（`config_version: '1.7'`，对应上游 `ibus_rime.yaml`）。

### 2.4 包内目录与路径

| 内容 | 路径 |
| --- | --- |
| 引擎 | `/usr/lib/keke-wubi/ibus-engine-keke`（统一用 `lib`，不用多架构 libdir：三种包共用一份安装树，一条路径好解释；组件描述写的是绝对路径） |
| 组件描述 | `/usr/share/ibus/component/keke.xml`（组件名 `im.kekewubi.KeKeWuBi`，引擎名 `keke`） |
| 数据 | `/usr/share/keke-wubi/rime-data`（51 个文件，12MB） |
| 图标 | `/usr/share/keke-wubi/icons`（`keke.png` 48px、`zh.png` 32px 由 K-512 生成，其余状态图标沿用上游） |
| 用户目录 | `~/.config/ibus/rime`（`KEKE_WUBI_USER_DATA_DIR` 或 `--user-dir` 可改） |
| 便捷脚本 | `/usr/bin/keke-wubi-add-input-source`（加/撤 GNOME 输入源） |
| 文档/许可 | `/usr/share/doc/keke-wubi`（三份 LICENSE + copyright） |

引擎与官方 `ibus-rime` 完全隔离：引擎名 `keke` vs `rime`、总线名 `im.kekewubi.KeKeWuBi` vs `im.rime.Rime`、数据与用户目录都不同。

### 2.5 相对上游改了什么（品牌替换点清单）

- `rime_main.c`：全量重写外壳 —— 去 gettext 改中文文案；用户目录 `g_get_user_config_dir()/ibus/rime`；新增 `--user-dir/--shared-dir/--build`；`--build` 走 `setup/initialize/start_maintenance(True)/join_maintenance_thread/finalize`，无桌面也能编译方案（安装后自检、远程机器都用它）。
- `rime_engine.c`：宏改 `KEKE_WUBI_ICONS_DIR`，属性文案中文（中文/英文/部署/同步/维护中），加 ibus 版本降级宏。
- `rime_settings.c`：读 `keke_rime.yaml`（`config_open("keke_rime")`）。
- `rime.xml.in`：组件名、中文 longname、symbol 用「可」，rank 1，homepage `keke.kim`。
- `CMakeLists.txt`：project `keke-wubi`；`RIME_DATA_DIR` 默认 `/usr/share/keke-wubi/rime-data`；支持注入 `Rime_INCLUDE_DIR`/`Rime_LIBRARIES`/`KEKE_EXTRA_LIBS` 走静态库。
- 删掉：`plum/`、`librime/`（submodule）、`po/`、`package/`（旧式打包脚本）、`.gitmodules`、`ibus_rime.yaml`、`cmake/FindRimeData.cmake`。

### 2.6 三种包，一份安装树

`package/make-stage.sh` 先拼出一份完整的「装完之后的 / 树」（引擎 + 组件描述 + 图标 + 12MB 数据 + 许可 + `keke-wubi-add-input-source` + VERSION），三种包都只是给这棵树套不同的外壳：

| 格式 | 怎么打 | 装法 | 依赖声明 |
| --- | --- | --- | --- |
| deb | `build-deb.sh`：写 `DEBIAN/`（control 由 `control.in` 生成）+ `dpkg-deb` | `apt install ./x.deb` | `ibus, libc6(>=2.35), libglib2.0-0 \| libglib2.0-0t64, libnotify4, libopencc1.1 \| libopencc1.1t64, libstdc++6` |
| rpm | `build-rpm.sh`：`rpmbuild -bb` 一个 `%install` 只 `cp -a` staging 的 spec | `dnf install ./x.rpm` | `ibus glib2 libnotify opencc glibc libstdc++` |
| tar.gz | `build-tarball.sh`：staging + `install.sh`/`uninstall.sh` | 解包后 `sudo ./install.sh` | 脚本里 `ldconfig -p` 粗检四个 so + 提示装什么 |

版本换算：deb 用 `1.6.1+keke1+n<日期>.<sha7>`；rpm 拆成 `Version: 1.6.1` / `Release: keke1+n<日期>.<sha7>`（rpm 的 Version 不吃 `+`）。CI 会 `diff` deb 与 tar.gz 的文件清单，确保三个包内容不会各自跑偏。

---

## 3. 仓库结构

```
rime_main.c / rime_engine.c / rime_settings.c / status_hint.c   引擎外壳
rime_config.h.in / rime.xml.in / CMakeLists.txt / Makefile      构建
data/shared/      prelude 4 份 + 可可基础配置 default.yaml + IBus 前端 keke_rime.yaml
data/keke/        可可配置快照（方案/词库/lua/img），SOURCE 记提交
tools/keke-sync.sh    按锁定提交重同步 data/keke（core.autocrlf=false，防 idx 字节被改）
tools/keke-bundle.sh  拼装 shared_data_dir + 白名单清理 + 自检
package/make-stage.sh     生成三种包共用的安装树（含自检）
package/build-librime.sh  编 librime.a（钉 1.16.0/a251145 + lua 插件 68f9c36 + 内置 lua 5.4.8）
package/build-deb.sh / build-rpm.sh / build-tarball.sh   三种包
package/rpm/keke-wubi.spec.in            rpm spec 模板
package/tarball/install.sh / uninstall.sh   tar.gz 的装/卸
package/keke-wubi-add-input-source       一键加/撤 GNOME 输入源
package/debian/           control.in / postinst / prerm / postrm / copyright
icons/                    keke.png(48) zh.png(32) 及上游状态图标
keke-data.lock            版本与四处提交锁
.github/workflows/build.yml
```

`tools/keke-bundle.sh` 的白名单清理是关键：只留 `keke_wubi_` 前缀的方案与词典，删掉所有 `*.custom.yaml`，然后断言 `schema_list` 里只有可可方案 —— 与 Windows 版「装完方案选单只出现自家方案」是同一条经验。

---

## 4. CI 流水线

一条流水线，两个架构，三种包，四个验收点。`build` 作业跑 `matrix: amd64(ubuntu-latest) / arm64(ubuntu-24.04-arm)`，容器统一 `ubuntu:22.04`（锁 glibc 2.35）→

1. **检出**：`git clone` 而不是 `actions/checkout`（仓库是 SHA-256 对象格式，checkout 的 `git init` 会报 `mismatched algorithms`，Win/Mac 版踩过）。
2. **装依赖**：`libibus-1.0-dev libnotify-dev libglib2.0-dev` + boost/glog/leveldb/marisa/yaml-cpp/opencc 的 dev 包 + `rpm`（rpmbuild）。lua 不装，源码内置。
3. **编 librime**：`package/build-librime.sh`，产物缓存到 `actions/cache`（`/opt/keke-deps`，key 带版本、两个提交与架构）；`nm -u librime.a` 断言没有残留 `lua_` 未定义符号。
4. **编引擎**：注入 `Rime_INCLUDE_DIR`、`Rime_LIBRARIES`、`KEKE_EXTRA_LIBS`（脚本里 `ls /usr/lib/*/libX.a` 拼），`cmake --build`。
5. **打三包**：`build-deb.sh` / `build-rpm.sh` / `build-tarball.sh`，版本 `1.6.1+keke1+n<日期>.<sha7>`。
6. **包内容自检**：deb `Depends` 里不能出现 `librime`/`liblua`；rpm `-qpl` 列出的必须包含引擎、组件 xml、四份方案、`lua/`、图标、便捷脚本；deb 与 tar.gz 文件清单 `diff` 为空。
7. **装包真部署自检**：`dpkg -i` → `ldd` 断言没有 `librime`/`liblua`（静态进去了）→ 建个普通用户跑 `ibus-engine-keke --build` → 断言 `keke_wubi_86.table.bin` 真的生成。**这一步是「能不能用」的总闸。**
8. **跨发行版可装性**：`install-check` 作业拿同一份 deb 在 `ubuntu:24.04` / `debian:bookworm` / `debian:trixie` 里 `apt-get install`，靠 `libglib2.0-0 | libglib2.0-0t64` 这类备选依赖过 t64 改名，装完跑 `--version`；`rpm-check` 作业拿 rpm 到 `fedora:latest` 里 `dnf install`，验证 rpm 的 `Requires` 名字是对的。
9. **产物**：artifact（按架构）+ `master` 上覆盖式 `nightly` 预发行，一次挂上 deb/rpm/tar.gz 与各自 sha256（单 tag 滚动，不按版本连打多个 tag）。

### 2.8 opencc 单独自带一份 .so（不留给发行版）

librime 1.16 硬链接 opencc，这一步没法省。但**同一个 soname 跨不过发行版**：

- Debian 12/13、Ubuntu 22.04/24.04：`libopencc.so.1.1`（Debian 13 是 `libopencc1.1t64`）
- **Fedora 45：`opencc-1.2.0`，soname 已经是 `libopencc.so.1.2`**

留成发行版依赖的话，rpm 装到 Fedora 上会直接 `nothing provides libopencc.so.1.1`；
就算装上了，一份二进制也只能对应一个 soname。做法：

- 引擎编译时加 `INSTALL_RPATH "\$ORIGIN"`；
- `package/make-stage.sh` 在装完之后 `ldd` 出编译时实际链进去的那份 opencc，
  按它自己的 soname 拷进 `/usr/lib/keke-wubi/`，再 `ldd` 一次断言引擎确实从包内取到；
- deb / rpm 都不再写 opencc 依赖：deb `Depends` 去掉 `libopencc1.1`，
  rpm 用 `%global __requires_exclude ^libopencc\.so` 挡住 rpmbuild 自动生成的 soname 硬依赖。

连带两个后果，都要认：

- opencc 自己依赖 `libmarisa.so.0`（各发行版 soname 一致、包名稳定），所以
  deb `Depends` 加了 `libmarisa0`；rpm 靠 rpmbuild 自动生成的 `libmarisa.so.0()(64bit)`，
  Fedora 上是 `marisa` 包，实装已验证。
- 简繁转换的**数据**不在包里（可可三套五笔方案不用 `simplifier`）。
  第三方方案要简繁转换，还得自己装发行版的 opencc 数据并把 `opencc_config` 写成绝对路径。
  这一点写进了 `package/THIRD-PARTY.md` 和 README 排错段。

---

## 5. 发版节奏

- 包版本跟随上游 `ibus-rime`：`1.6.1+keke<修订号>`；nightly 追加 `+nYYYYMMDD.<sha7>`，不写回仓库。
- 先发 nightly 让人实测，稳定后再打正式 tag（与 Mac 版一致）。
- 配置更新：跟 Mac 版一样可以加一个 `keke_wubi_update_Linux.sh`（`/bin/sh`，fail-closed + sha256 校验，整份覆盖 `data/keke` 那部分），本轮未做，等你要。

---

## 6. 云端实测结果（CI 全绿）

`nightly` 预发行：<https://github.com/KeKeWubi/LinuxInOne-KeKeWubi/releases/tag/nightly>

| 产物（amd64 / arm64 各一份） | 大小 |
| --- | --- |
| `keke-wubi_<版本>_amd64.deb` / `_arm64.deb` | 4.3 MB |
| `keke-wubi-<版本>-<修订>.x86_64.rpm` / `.aarch64.rpm` | 6.8 MB / 6.7 MB |
| `keke-wubi-<版本>-amd64.tar.gz` / `-arm64.tar.gz` | 6.8 MB / 6.7 MB |

版本号形如 `1.6.1+keke1+n20261231.<sha7>`（sha 跟着提交走）。`nightly` 只留当次
构建的 12 个文件（6 个包 + 6 个 sha256），旧的会在上传前先删掉。

每个字段都有对应证据：

- **编得过**：自编 librime 1.16.0（`a251145`）+ lua 插件（`68f9c36`）+ lua 5.4.8 + glog 0.6.0，`nm -u librime.a` 断言无 ` U lua_` 残留。
- **装得上、跑得起来**：jammy 容器里 `dpkg`/`apt` 装包 → `ldd` 断言没有 `librime`/`liblua` → 建普通用户跑 `ibus-engine-keke --build`，四个方案全部编译出来（`keke_wubi_86/98/nc/pinyin` 的 `.table.bin`、`.prism.bin`、`.reverse.bin`），日志 `部署结束: 成功`。
- **三种包内容一致**：deb 文件清单与 tar.gz 逐条 `diff` 为空，rpm `-qpl` 同样对齐（`✅ 三种包内容一致`）。
- **跨发行版**：同一份 deb 在 `debian:bookworm`、`debian:trixie`、`ubuntu:24.04` 装成功并 `--version`；rpm 在 `fedora:latest`（opencc 已是 1.2 的 Fedora 45）装成功，`ldd` 断言 opencc 从 `/usr/lib/keke-wubi/` 取。
- **arm64**：`ubuntu-24.04-arm` 真机跑通全流程，不是交叉编译、不是 qemu。

**仍需真机 / 你确认**（云容器里没有 ibus daemon，只能验到「装得上、跑得了、部署得动」）：

- 22.04 / 24.04 实体机 `ibus restart` 后输入源列表里出现「可可五笔」，能切、能上屏、候选窗位置正常。
- GNOME 下 `keke-wubi-add-input-source` 加/撤输入源的实际效果。
- Wayland 会话下的内嵌预编辑（<1.5.32 的 ibus 会退回浮窗预编辑，这是有意降级）。
- 一台 arm64 实机。

---

## 7. 你的四个决定（已落进代码）

| 问题 | 你的决定 | 落地位置 |
| --- | --- | --- |
| 包格式 | **deb + rpm + tar.gz** | `package/build-{deb,rpm,tarball}.sh` + CI 三包 + Fedora/Debian/Ubuntu 验装 |
| 自带内核 | **接受**（约 12–13MB 安装体积、安全更新随包发） | `build-librime.sh` 静态链接；deb Depends 里没有 librime |
| 用户目录 | **随大流** `~/.config/ibus/rime` | `rime_main.c`（环境变量/`--user-dir` 仍可覆盖，README 写了共用 ibus-rime 的注意点） |
| 便捷脚本 + arm64 | **都要** | `package/keke-wubi-add-input-source`；CI `matrix` 出 amd64 + arm64 |

---

## 8. 现在到「第一版」还差什么

nightly 已经能装能跑，剩下的都是取舍问题，**等你拍板我才动手**：

1. **版本号定名**：`1.6.1+keke1`（跟 ibus-rime 上游走）还是自己起 `1.0.0`？现在用的是前者。
2. **正式 tag**：`1.6.1-keke1`（deb 与 rpm 各自展开），`release.yml` 已经从「只更新 nightly」扩到「打正式 tag 也走一遍三包 + 验装」，但要不要发、什么时候发由你定。
3. **配置更新脚本**：`keke_wubi_update_Linux.sh`（对齐 Mac 的 `keke_wubi_update_macOS.command`：fail-closed + sha256 校验，整份覆盖数据目录）。本轮没做。
4. **Arch / AUR**：要不要顺手出 `PKGBUILD`（tar.gz 版本基本是现成的）。
5. **签名**：现在不签名（与 Mac 版一致），`apt install ./x.deb` 会提示未签名包。要不要走自签或 SignPath。
6. **ibus 版本策略**：目前一份二进制通吃 ibus 1.5.26 以上（靠编译期降级）。若你想在 1.5.32+ 上强制用内嵌预编辑，得另出一份；不建议。

---

## 9. 风险清单

| 风险 | 影响 | 处理 |
| --- | --- | --- |
| librime 静态链接依赖顺序/符号缺 | 引擎链接失败 | `KEKE_EXTRA_LIBS` 放最后 + `stdc++`；CI 第一步就会暴露 |
| boost 1.74 是 1.16 的最低要求，正好卡线 | 将来升级 librime 会破 | 版本钉死在 `keke-data.lock`，升级时同步抬 boost |
| glib 的 t64 改名（24.04/Debian 13） | 装不上 | `Depends` 用 `libglib2.0-0 \| libglib2.0-0t64` |
| opencc soname 各发行版不同（Fedora 已是 1.2） | rpm 装不上 / 换发行版跑不起来 | opencc 随包自带、引擎走 `$ORIGIN`；`__requires_exclude` 挡住自动依赖 |
| rpm 架构名：`--target arm64` 时 rpm 4.17 不展开 `%{_arch}` | `%files` 全炸、rpm 出不来 | `build-rpm.sh` 把 deb 的 amd64/arm64 映射成 x86_64/aarch64 再传给 rpmbuild |
| 老 ibus 缺新特性 | 预编辑浮窗而非内嵌 | 已在 README「已知限制」写明 |
| Wayland 下内嵌预编辑表现 | 少数客户端候选窗位置偏 | 属 ibus 侧行为，文档里给「部署后重启」建议 |
| 无签名 | `apt install` 会提示未签名包 | 与 Mac 版一致（不签名）；将来可走 SignPath 或自签 |
| liblua soname 各发行版不同（`liblua5.4.so.0` vs `liblua-5.4.so.0`） | rpm/tar.gz 到了 Fedora 跑不起来 | 内置 lua 源码静态编译，`nm -u` 断言无动态残留 |
| rpmbuild 在 Ubuntu 容器里的 brp 检查 | rpm 打包报错 | 用 `debug_package %{nil}` + `w9.gzdio`；CI 里有 Fedora 实装兜底 |
| 与官方 ibus-rime 共用用户目录 | 切换时互相触发重新部署 | 已在 README「已知限制」写明，可用 `KEKE_WUBI_USER_DATA_DIR` 隔离 |
| arm64 runner 配额（`ubuntu-24.04-arm`） | 首个 arm64 构建排队/无权限 | 公开仓库免费；若不可用则退回 `docker/setup-qemu` 模拟（慢但可跑） |

---

## 10. 这次踩掉的坑（都已在仓库里修掉）

| 现象 | 根因 | 修法 |
| --- | --- | --- |
| 容器里第一步就 `set -o pipefail: invalid option` | GitHub 容器的默认 shell 是 dash | workflow 顶层 `defaults.run.shell: bash` |
| 编 librime 报 `IsGoogleLoggingInitialized` 未定义 | jammy 的 `libgoogle-glog-dev` 实际是 0.4.0 代码 | `build-librime.sh` 自编 glog 0.6.0 静态库，`-DGlog_INCLUDE_PATH/-DGlog_LIBRARY` |
| 链接报 `exp@@GLIBC_2.29` DSO missing | 静态 librime 的 `user_db.cc` 用了 `exp` | `target_link_libraries` 补 `m` |
| 链接报 snappy 符号 | `libleveldb.a` 的压缩后端 | 加 `libsnappy-dev` 与 `libsnappy.a` |
| `dpkg -i` 报 `depends on ibus (>= 1.5.0)` 未满足 | 容器只有 `libibus-1.0-dev`，没有 `ibus` 本体 | 改用 `apt-get install` 让依赖自动解 |
| `apt-get install dist/x.deb` 报 `E: Release '…deb' for 'dist' was not found` | apt 把相对路径当成了仓库名 | 传绝对路径（`"$PWD"/dist/*.deb`） |
| Fedora 上 `nothing provides libopencc.so.1.1` | Fedora 45 的 opencc 已是 soname 1.2 | opencc 随包自带 + `$ORIGIN`，rpm 挡住自动依赖 |
| deb 装完 `libmarisa.so.0` 找不到 | 自带的那份 opencc 依赖 libmarisa | deb `Depends` 加 `libmarisa0`（rpm 自动生成） |
| arm64 的 rpm `%files` 报 `File not found … %{_arch}` | `rpmbuild --target arm64`：rpm 4.17 认不出这个架构名，`%{_arch}` 不展开 | `build-rpm.sh` 映射 arm64→aarch64、amd64→x86_64 |
| `git push` 报 `does not support this repository's hash algorithm` | 新仓库是 SHA-256 对象格式 | `git init --object-format=sha256` |
