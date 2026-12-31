cmake_minimum_required(VERSION 3.16)
project(keke-wubi LANGUAGES C)

# 产品版本号：跟随上游 ibus-rime 的版本，后缀 keke 修订号由发版脚本覆盖。
set(keke_wubi_version "1.6.1" CACHE STRING "可可五笔 Linux 版版本号")

include(GNUInstallDirs)

# 统一装到 /usr/lib/keke-wubi，不用多架构 libdir（lib/x86_64-linux-gnu）。
# 理由：deb / rpm / tar.gz 三种包都用同一份安装树，同一套路径规则；
# 引擎的绝对路径写死在组件描述里，一条路径好解释、好排错。
# 一台机器只会有一个架构，不存在冲突。
set(CMAKE_INSTALL_LIBDIR "lib" CACHE PATH "架构相关库目录（统一用 lib）" FORCE)
set(CMAKE_INSTALL_LIBEXECDIR "lib" CACHE PATH "" FORCE)

# 随包分发的 Rime 共享数据目录。刻意与发行版的 /usr/share/rime-data 分开：
# 发行版的 rime-data 只有明月拼音等上游方案，装在一起会互相覆盖。
if(NOT RIME_DATA_DIR)
  set(RIME_DATA_DIR "/usr/share/keke-wubi/rime-data" CACHE PATH "随包 Rime 数据目录")
endif()
message(STATUS "RIME_DATA_DIR = ${RIME_DATA_DIR}")

set(keke_icons_dir "${CMAKE_INSTALL_FULL_DATADIR}/keke-wubi/icons")

# 引擎放 /usr/lib/keke-wubi（不带架构后缀），三种包格式共用同一份安装树。
# ibus 的组件描述里写的是绝对路径，放哪个目录都能跑。
set(keke_libexec_full "${CMAKE_INSTALL_FULL_LIBDIR}/keke-wubi")

find_package(PkgConfig REQUIRED)
pkg_check_modules(IBus REQUIRED ibus-1.0)
pkg_check_modules(LIBNOTIFY REQUIRED libnotify)

# librime：优先用显式传入的 Rime_INCLUDE_DIR / Rime_LIBRARIES（静态自带时由
# package/build-librime.sh 给出），否则退回上游的 find_package(Rime)（走 rime.pc）。
if(NOT Rime_INCLUDE_DIR OR NOT Rime_LIBRARIES)
  find_package(Rime REQUIRED)
endif()
message(STATUS "Rime: ${Rime_LIBRARIES} (include ${Rime_INCLUDE_DIR})")

configure_file(
  "${CMAKE_CURRENT_SOURCE_DIR}/rime_config.h.in"
  "${CMAKE_CURRENT_BINARY_DIR}/rime_config.h"
  @ONLY)

include_directories(
  "${CMAKE_CURRENT_BINARY_DIR}"
  ${IBus_INCLUDE_DIRS}
  ${LIBNOTIFY_INCLUDE_DIRS}
  ${Rime_INCLUDE_DIR})

aux_source_directory(. KEKE_SRC)
add_executable(ibus-engine-keke ${KEKE_SRC})

# KEKE_EXTRA_LIBS：静态链接 librime 时补齐它的 C++ 依赖
# （boost_regex/glog/leveldb/marisa/opencc/yaml-cpp/lua），由 CI 或打包脚本传入。
target_link_libraries(ibus-engine-keke
  ${IBus_LIBRARIES}
  ${LIBNOTIFY_LIBRARIES}
  ${Rime_LIBRARIES}
  ${KEKE_EXTRA_LIBS}
  stdc++
  ${CMAKE_DL_LIBS}
  pthread
  m)   # 静态 librime 里 user_db 等用到 exp/log，必须显式带 -lm

# opencc 单独自带：Debian/Ubuntu 的 soname 是 libopencc.so.1.1，Fedora 45 已经
# 升到 libopencc.so.1.2，动态依赖到哪个发行版都跨不过去。make-stage.sh 会把
# 编译时用到的那个 .so 一起塞进 /usr/lib/keke-wubi，所以这里给引擎加 $ORIGIN，
# 让它先在同一目录里找。
set_target_properties(ibus-engine-keke PROPERTIES
  INSTALL_RPATH "\$ORIGIN")

configure_file(
  "${CMAKE_CURRENT_SOURCE_DIR}/rime.xml.in"
  "${CMAKE_CURRENT_BINARY_DIR}/keke.xml"
  @ONLY)

install(TARGETS ibus-engine-keke DESTINATION "${CMAKE_INSTALL_LIBDIR}/keke-wubi")
install(DIRECTORY icons DESTINATION "${CMAKE_INSTALL_DATADIR}/keke-wubi"
        FILES_MATCHING PATTERN "*.png")
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/keke.xml"
        DESTINATION "${CMAKE_INSTALL_DATADIR}/ibus/component")

# 数据目录（方案/词库/lua/前端配置）由 tools/keke-bundle.sh 在打包阶段拼装，
# 不放进 CMake：它要读仓库里的 data/ 并做白名单清理，用 CMake 描述反而更难改。
