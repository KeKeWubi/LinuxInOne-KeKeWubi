#!/usr/bin/env bash
#
# 打 rpm（Fedora / RHEL / openSUSE 系）。用同一份安装树，内容与 deb 一致。
#
# 用法：package/build-rpm.sh [构建目录]
#
# 需要 rpmbuild（Ubuntu 上 `apt install rpm` 即可，rpmbuild 只做打包不做编译，
# 所以不需要 Fedora 环境；二进制本身是按 glibc 2.35 基线编的静态内核）。
#
# 环境变量：
#   KEKE_VERSION  包版本（默认读 keke-data.lock）
#   KEKE_ARCH     rpm 架构名，默认由 uname -m 推（x86_64 / aarch64）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${1:-${ROOT}/build}"

VERSION="${KEKE_VERSION:-}"
if [[ -z "${VERSION}" && -f "${ROOT}/keke-data.lock" ]]; then
    VERSION="$(sed -n 's/^version=//p' "${ROOT}/keke-data.lock" | head -1)"
fi
VERSION="${VERSION:-1.6.1+keke1}"

# 1.6.1+keke1 → RPM_VERSION=1.6.1 RPM_RELEASE=keke1+n20260101.abc1234
RPM_VERSION="${VERSION%%+*}"
RPM_RELEASE="${VERSION#*+}"
[[ "${RPM_RELEASE}" == "${VERSION}" ]] && RPM_RELEASE="1"

# deb 用 amd64/arm64，rpm 用 x86_64/aarch64：rpmbuild 的 --target 只认后者，
# 传 arm64 时 Ubuntu 的 rpm 4.17 认不出这个架构，%{_arch} 会不展开、%files 全炸。
ARCH="${KEKE_ARCH:-$(uname -m)}"
case "${ARCH}" in
    amd64|x86_64|x86-64) RPM_ARCH="x86_64" ;;
    arm64|aarch64)       RPM_ARCH="aarch64" ;;
    *)                   RPM_ARCH="${ARCH}" ;;
esac

command -v rpmbuild >/dev/null 2>&1 || {
    echo "缺 rpmbuild（Ubuntu: apt install rpm）" >&2
    exit 1
}

STAGE="$(mktemp -d)"
TOPDIR="$(mktemp -d)"
trap 'rm -rf "${STAGE}" "${TOPDIR}"' EXIT

KEKE_VERSION="${VERSION}" "${ROOT}/package/make-stage.sh" "${STAGE}" "${BUILD}"

mkdir -p "${TOPDIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
sed -e "s|@RPM_VERSION@|${RPM_VERSION}|g" \
    -e "s|@RPM_RELEASE@|${RPM_RELEASE}|g" \
    -e "s|@STAGEDIR@|${STAGE}|g" \
    "${ROOT}/package/rpm/keke-wubi.spec.in" > "${TOPDIR}/SPECS/keke-wubi.spec"

echo "== rpmbuild（${RPM_VERSION}-${RPM_RELEASE}，${RPM_ARCH}）"
rpmbuild -bb \
    --define "_topdir ${TOPDIR}" \
    --define "_binary_payload w9.gzdio" \
    --define "debug_package %{nil}" \
    --target "${RPM_ARCH}" \
    "${TOPDIR}/SPECS/keke-wubi.spec" >/dev/null

OUT="${ROOT}/dist"
mkdir -p "${OUT}"
RPM="$(find "${TOPDIR}/RPMS" -name 'keke-wubi-*.rpm' | head -1)"
[[ -n "${RPM}" ]] || { echo "rpmbuild 没出包" >&2; exit 1; }
cp "${RPM}" "${OUT}/keke-wubi-${RPM_VERSION}-${RPM_RELEASE}.${RPM_ARCH}.rpm"
RPM="${OUT}/keke-wubi-${RPM_VERSION}-${RPM_RELEASE}.${RPM_ARCH}.rpm"

( cd "${OUT}" && sha256sum "$(basename "${RPM}")" > "$(basename "${RPM}").sha256" )

echo
echo "产物：${RPM}（$(du -h "${RPM}" | cut -f1)）"
cat "${RPM}.sha256"
