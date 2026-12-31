#!/usr/bin/env bash
#
# 编译「自带」的 librime（静态）与 librime-lua 插件，装到 PREFIX（默认 /opt/keke-deps）。
#
# 为什么自带：发行版的 librime 版本跨度极大（Debian 11 是 1.x，Ubuntu 22.04 是 1.7.3，
# Ubuntu 24.04 是 1.10，新发行版到 1.19），而且 lua 插件在多数发行版里是单独的包、
# 未必启用。可可五笔的方案重度依赖 lua（分号英文、Shift 双模式、生僻字引导、字表过滤…），
# 少了插件就只是半残。所以和 Windows/macOS 版一样：内核跟方案一起打进去。
#
# 版本锁定与 macOS 版一致（librime 1.16.0 / a251145），lua 插件取 Debian 给 1.16.1
# 配的同一提交（git20250707 / 68f9c36），这样四个平台的候选行为尽量一致。
#
# 依赖（Ubuntu 22.04 jammy，全部来自官方源，且都自带 .a 静态库）：
#   build-essential cmake ninja-build pkg-config curl ca-certificates xz-utils
#   libboost1.74-dev libboost-regex1.74-dev libsnappy-dev
#   libleveldb-dev libmarisa-dev libyaml-cpp-dev libopencc-dev
#
# glog 不用系统的：jammy 的 libgoogle-glog-dev 是 0.4.0 代码，没有
# google::IsGoogleLoggingInitialized()（librime 1.16 用了它），编译会直接失败。
# 这里顺手编一个 glog 0.6.0 静态库，和 librime 一起装进 PREFIX。
#
# lua 不用系统的 liblua5.4-dev：各发行版 liblua 的 soname 不一样
# （Debian/Ubuntu 是 liblua5.4.so.0，Fedora 是 liblua-5.4.so.0），
# 动态链一个 .so 就没法同一份二进制用在 rpm / tar.gz 上。
# 这里把 lua 源码塞进插件的 thirdparty/lua5.4，让它编成静态对象并进 librime.a。
#
# 用法：package/build-librime.sh [PREFIX]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX="${1:-/opt/keke-deps}"

LIBRIME_VERSION="1.16.0"
LIBRIME_COMMIT="a251145"
LUA_PLUGIN_COMMIT="68f9c36"
LUA_VERSION="5.4.8"
GLOG_VERSION="0.6.0"

CACHE="${KEKE_CACHE:-${ROOT}/.cache}"
SRC="${CACHE}/src"
BUILD="${ROOT}/build/deps"
mkdir -p "${SRC}" "${BUILD}" "${PREFIX}"

fetch() { # fetch <url> <out>
    local url="$1" out="$2"
    if [[ ! -s "${out}" ]]; then
        echo "下载 ${url}"
        curl -L --fail --retry 3 -o "${out}" "${url}"
    fi
}

# 1) librime 源码 ------------------------------------------------------------
LIBRIME_TGZ="${SRC}/librime-${LIBRIME_COMMIT}.tar.gz"
fetch "https://github.com/rime/librime/archive/${LIBRIME_COMMIT}.tar.gz" "${LIBRIME_TGZ}"
rm -rf "${SRC}/librime"
mkdir -p "${SRC}/librime"
tar -xzf "${LIBRIME_TGZ}" -C "${SRC}/librime" --strip-components=1

# 2) lua 插件 + 内置 lua 源码 ----------------------------------------------
LUA_TGZ="${SRC}/librime-lua-${LUA_PLUGIN_COMMIT}.tar.gz"
fetch "https://github.com/hchunhui/librime-lua/archive/${LUA_PLUGIN_COMMIT}.tar.gz" "${LUA_TGZ}"
rm -rf "${SRC}/librime/plugins/lua"
mkdir -p "${SRC}/librime/plugins/lua"
tar -xzf "${LUA_TGZ}" -C "${SRC}/librime/plugins/lua" --strip-components=1

# 插件 CMake：thirdparty/lua5.4/lua.h 存在就走「in-tree lua」，否则去 pkg-config
# 找动态库。拷进去即静态；lua.c（解释器 main）与 luac.c（编译器）必须删掉，
# 否则和引擎自己的 main 撞符号。
LUA_SRC_TGZ="${SRC}/lua-${LUA_VERSION}.tar.gz"
fetch "https://www.lua.org/ftp/lua-${LUA_VERSION}.tar.gz" "${LUA_SRC_TGZ}"
LUA_THIRD="${SRC}/librime/plugins/lua/thirdparty/lua5.4"
rm -rf "${LUA_THIRD}"
mkdir -p "${LUA_THIRD}"
tar -xzf "${LUA_SRC_TGZ}" -C "${LUA_THIRD}" --strip-components=2 "lua-${LUA_VERSION}/src"
rm -f "${LUA_THIRD}/lua.c" "${LUA_THIRD}/luac.c"
[[ -f "${LUA_THIRD}/lua.h" ]] || { echo "lua 源码解包失败（缺 lua.h）" >&2; exit 1; }
echo "内置 lua ${LUA_VERSION}：$(ls "${LUA_THIRD}"/*.c | wc -l) 个 .c"

# 3) glog 0.6.0（静态） ------------------------------------------------------
#    系统 glog 太老（0.4.0）编不过 librime 1.16，自带一个新的一起静态链。
if [[ ! -f "${PREFIX}/lib/libglog.a" ]]; then
    GLOG_TGZ="${SRC}/glog-${GLOG_VERSION}.tar.gz"
    fetch "https://github.com/google/glog/archive/refs/tags/v${GLOG_VERSION}.tar.gz" "${GLOG_TGZ}"
    rm -rf "${SRC}/glog"
    mkdir -p "${SRC}/glog"
    tar -xzf "${GLOG_TGZ}" -C "${SRC}/glog" --strip-components=1
    cmake -S "${SRC}/glog" -B "${BUILD}/glog" \
        -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_SHARED_LIBS=OFF \
        -DWITH_GFLAGS=OFF -DWITH_GTEST=OFF -DWITH_UNWIND=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DCMAKE_INSTALL_PREFIX="${PREFIX}"
    cmake --build "${BUILD}/glog" -j"$(nproc)"
    cmake --install "${BUILD}/glog"
fi
[[ -f "${PREFIX}/lib/libglog.a" ]] || { echo "glog 静态库没编出来" >&2; exit 1; }

# 4) 依赖定位 ---------------------------------------------------------------
OPENCC_SO="$(ls /usr/lib/*/libopencc.so 2>/dev/null | head -1 || true)"
[[ -n "${OPENCC_SO}" ]] || { echo "缺 libopencc-dev（找不到 libopencc.so）" >&2; exit 1; }

# librime 1.16 在 BUILD_STATIC 下会去找 opencc 的 .a，但 Debian/Ubuntu 的
# libopencc-dev 只带 .so。这里显式钉住 .so（动态链接只剩它一个），其余依赖仍是 .a。
# 可可配置不用简繁转换（方案里没有 simplifier），opencc 只是 librime 的硬链接依赖。
for lib in libboost_regex.a libleveldb.a libsnappy.a libmarisa.a libyaml-cpp.a; do
    ls /usr/lib/*/"${lib}" >/dev/null 2>&1 || {
        echo "缺静态库 ${lib}：检查 libboost-regex1.74-dev / libleveldb-dev / libsnappy-dev / libmarisa-dev / libyaml-cpp-dev" >&2
        exit 1
    }
done

GENERATOR="Unix Makefiles"
command -v ninja >/dev/null 2>&1 && GENERATOR="Ninja"

# 5) 编译并安装 -------------------------------------------------------------
echo "编译 librime ${LIBRIME_VERSION}（${LIBRIME_COMMIT}）+ librime-lua（${LUA_PLUGIN_COMMIT}）"
rm -rf "${BUILD}/librime"
cmake -S "${SRC}/librime" -B "${BUILD}/librime" -G "${GENERATOR}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_STATIC=ON \
    -DBUILD_TEST=OFF \
    -DENABLE_LOGGING=ON \
    -DGlog_INCLUDE_PATH="${PREFIX}/include" \
    -DGlog_LIBRARY="${PREFIX}/lib/libglog.a" \
    -DOpencc_LIBRARY="${OPENCC_SO}" \
    -DCMAKE_INSTALL_PREFIX="${PREFIX}"
cmake --build "${BUILD}/librime" -j"$(nproc)"
cmake --install "${BUILD}/librime"

# 6) 把引擎要补的静态库写成一个文件，CI 与 README 直接读，避免各处 glob 走样
EXTRA_LIBS="$(ls /usr/lib/*/libboost_regex.a);${PREFIX}/lib/libglog.a;$(ls /usr/lib/*/libleveldb.a);$(ls /usr/lib/*/libsnappy.a);$(ls /usr/lib/*/libmarisa.a);$(ls /usr/lib/*/libyaml-cpp.a);${OPENCC_SO}"
printf '%s' "${EXTRA_LIBS}" > "${PREFIX}/keke-extra-libs"

echo
echo "已装到 ${PREFIX}："
ls -l "${PREFIX}/lib/librime.a" "${PREFIX}/lib/libglog.a" "${PREFIX}/include/rime_api.h" 2>/dev/null || true
echo "静态链接引擎时需要的额外库（已写入 ${PREFIX}/keke-extra-libs）："
echo "  ${EXTRA_LIBS}"
