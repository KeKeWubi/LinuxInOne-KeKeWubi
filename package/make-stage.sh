#!/usr/bin/env bash
#
# 把编译产物拼成一份「安装树」：staging 目录里的内容就是装到 / 之后的样子。
# deb / rpm / tar.gz 三种包都用这一份树，保证三个包内容逐字节一致。
#
# 用法：package/make-stage.sh <staging 目录> [构建目录]
#
# 环境变量：
#   KEKE_VERSION  写进版本文件（默认读 keke-data.lock 的 version=）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE="${1:?用法: make-stage.sh <staging 目录> [构建目录]}"
BUILD="${2:-${ROOT}/build}"

PREFIX="${KEKE_PREFIX:-/usr}"

VERSION="${KEKE_VERSION:-}"
if [[ -z "${VERSION}" && -f "${ROOT}/keke-data.lock" ]]; then
    VERSION="$(sed -n 's/^version=//p' "${ROOT}/keke-data.lock" | head -1)"
fi
VERSION="${VERSION:-1.6.1+keke1}"

[[ -x "${BUILD}/ibus-engine-keke" ]] || {
    echo "找不到 ${BUILD}/ibus-engine-keke，先编译引擎" >&2
    exit 1
}

mkdir -p "${STAGE}"

echo "== 安装引擎、组件描述、图标（prefix=${PREFIX}，版本 ${VERSION}）"
DESTDIR="${STAGE}" cmake --install "${BUILD}" --strip --prefix "${PREFIX}"

echo "== 自带 opencc 动态库"
# librime 1.16 硬链接 opencc，而各发行版 soname 不一样（Debian/Ubuntu 1.1、
# Fedora 45 已是 1.2），留成发行版依赖的话同一份二进制跨不过去。
# 引擎已带 $ORIGIN，把编译时实际链进去的那份 .so 放到同目录即可。
ENGINE_STAGED="${STAGE}${PREFIX}/lib/keke-wubi/ibus-engine-keke"
OPENCC_SO="$(ldd "${ENGINE_STAGED}" | awk '/libopencc\.so/ {print $3; exit}')"
if [[ -n "${OPENCC_SO}" && -f "${OPENCC_SO}" ]]; then
    OPENCC_SONAME="$(readelf -d "${OPENCC_SO}" | sed -n 's/.*Library soname: \[\(.*\)\]/\1/p')"
    [[ -n "${OPENCC_SONAME}" ]] || { echo "读不出 libopencc 的 soname" >&2; exit 1; }
    install -m 0755 "${OPENCC_SO}" "${STAGE}${PREFIX}/lib/keke-wubi/${OPENCC_SONAME}"
    command -v strip >/dev/null 2>&1 && strip --strip-unneeded "${STAGE}${PREFIX}/lib/keke-wubi/${OPENCC_SONAME}" || true
    # 装到 stage 里之后再解一次：必须命中 stage 里那份，且不能有 not found
    ldd "${ENGINE_STAGED}" | grep -q "${STAGE}${PREFIX}/lib/keke-wubi/${OPENCC_SONAME}" || {
        echo "引擎没从自带目录里取 opencc（RPATH 没生效？）" >&2; ldd "${ENGINE_STAGED}" >&2 || true; exit 1; }
    if ldd "${ENGINE_STAGED}" | grep -q 'not found'; then
        echo "自带依赖还没配齐" >&2
        ldd "${ENGINE_STAGED}" >&2 || true
        exit 1
    fi
    echo "   自带 ${OPENCC_SONAME}（它自己的动态依赖见下，deb/rpm 的 Depends 要跟上）"
    ldd "${STAGE}${PREFIX}/lib/keke-wubi/${OPENCC_SONAME}" | grep -vE 'linux-vdso|ld-linux' | sed 's/^/     /'
    if ldd "${STAGE}${PREFIX}/lib/keke-wubi/${OPENCC_SONAME}" | grep -q 'not found'; then
        echo "自带 opencc 有找不到的依赖" >&2
        exit 1
    fi
else
    echo "   引擎没有链 opencc，跳过" >&2
fi

echo "== 拼装 Rime 数据目录"
"${ROOT}/tools/keke-bundle.sh" "${STAGE}/usr/share/keke-wubi/rime-data"

echo "== 放便捷脚本"
install -D -m 0755 "${ROOT}/package/keke-wubi-add-input-source" \
    "${STAGE}/usr/bin/keke-wubi-add-input-source"

echo "== 放许可与说明"
DOC="${STAGE}/usr/share/doc/keke-wubi"
mkdir -p "${DOC}"
cp "${ROOT}/LICENSE" "${DOC}/LICENSE-GPLv3.txt"
cp "${ROOT}/data/keke/LICENSE" "${DOC}/LICENSE-KeKeWubi.txt"
cp "${ROOT}/data/shared/LICENSE-rime-prelude.txt" "${DOC}/LICENSE-rime-prelude.txt"
cp "${ROOT}/package/debian/copyright" "${DOC}/copyright"
cp "${ROOT}/package/THIRD-PARTY.md" "${DOC}/THIRD-PARTY.md"
cp "${ROOT}/README.md" "${DOC}/README.md"
printf '%s\n' "${VERSION}" > "${STAGE}/usr/share/keke-wubi/VERSION"

# 自检：三个包共用的底线
find "${STAGE}" -type f -name ibus-engine-keke | grep -q . || { echo "缺少引擎可执行文件" >&2; exit 1; }
[[ -f "${STAGE}/usr/share/ibus/component/keke.xml" ]] || { echo "缺少 keke.xml 组件描述" >&2; exit 1; }
[[ -f "${STAGE}/usr/share/keke-wubi/rime-data/default.yaml" ]] || { echo "缺少数据目录" >&2; exit 1; }
[[ -x "${STAGE}/usr/bin/keke-wubi-add-input-source" ]] || { echo "缺少输入源便捷脚本" >&2; exit 1; }

echo "== 安装树就绪：$(du -sh "${STAGE}" | cut -f1)"
