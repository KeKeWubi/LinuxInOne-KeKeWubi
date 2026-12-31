#!/usr/bin/env bash
#
# 打 deb（apt / dpkg 系）。安装树由 make-stage.sh 生成，deb / rpm / tar.gz 内容一致。
#
# 用法：
#   package/build-librime.sh            # 先编自带 librime（一次就够）
#   cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
#         -DRime_INCLUDE_DIR=/opt/keke-deps/include \
#         -DRime_LIBRARIES=/opt/keke-deps/lib/librime.a \
#         -DKEKE_EXTRA_LIBS="..."        # 见 build-librime.sh 输出
#   cmake --build build
#   package/build-deb.sh build          # 出包到 dist/
#
# 环境变量：
#   KEKE_VERSION  包版本（默认读 keke-data.lock）
#   KEKE_ARCH     目标架构，默认 dpkg --print-architecture
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${1:-${ROOT}/build}"
ARCH="${KEKE_ARCH:-$(dpkg --print-architecture)}"

VERSION="${KEKE_VERSION:-}"
if [[ -z "${VERSION}" && -f "${ROOT}/keke-data.lock" ]]; then
    VERSION="$(sed -n 's/^version=//p' "${ROOT}/keke-data.lock" | head -1)"
fi
VERSION="${VERSION:-1.6.1+keke1}"

STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

KEKE_VERSION="${VERSION}" "${ROOT}/package/make-stage.sh" "${STAGE}" "${BUILD}"

echo "== 写 DEBIAN/"
mkdir -p "${STAGE}/DEBIAN"
SIZE="$(du -sk "${STAGE}" | cut -f1)"
sed -e "s/@VERSION@/${VERSION}/g" \
    -e "s/@ARCH@/${ARCH}/g" \
    -e "s/@SIZE@/${SIZE}/g" \
    "${ROOT}/package/debian/control.in" > "${STAGE}/DEBIAN/control"
install -m 0755 "${ROOT}/package/debian/postinst" "${STAGE}/DEBIAN/postinst"
install -m 0755 "${ROOT}/package/debian/prerm" "${STAGE}/DEBIAN/prerm"
install -m 0755 "${ROOT}/package/debian/postrm" "${STAGE}/DEBIAN/postrm"

OUT="${ROOT}/dist"
mkdir -p "${OUT}"
DEB="${OUT}/keke-wubi_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "${STAGE}" "${DEB}" >/dev/null

( cd "${OUT}" && sha256sum "$(basename "${DEB}")" > "$(basename "${DEB}").sha256" )

echo
echo "产物：${DEB}（$(du -h "${DEB}" | cut -f1)）"
cat "${DEB}.sha256"
