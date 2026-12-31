#!/usr/bin/env bash
#
# 打通用 tar.gz（不入包管理的机器、Container 镜像、别的发行版）。
# 同一份安装树 + install.sh / uninstall.sh，解包后 `sudo ./install.sh` 即可。
#
# 用法：package/build-tarball.sh [构建目录]
#
# 环境变量：
#   KEKE_VERSION  版本（默认读 keke-data.lock）
#   KEKE_ARCH     架构名，默认 dpkg 名（amd64 / arm64）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${1:-${ROOT}/build}"
ARCH="${KEKE_ARCH:-$(dpkg --print-architecture 2>/dev/null || uname -m)}"

VERSION="${KEKE_VERSION:-}"
if [[ -z "${VERSION}" && -f "${ROOT}/keke-data.lock" ]]; then
    VERSION="$(sed -n 's/^version=//p' "${ROOT}/keke-data.lock" | head -1)"
fi
VERSION="${VERSION:-1.6.1+keke1}"

STAGE="$(mktemp -d)"
PKG="$(mktemp -d)"
trap 'rm -rf "${STAGE}" "${PKG}"' EXIT

KEKE_VERSION="${VERSION}" "${ROOT}/package/make-stage.sh" "${STAGE}" "${BUILD}"

NAME="keke-wubi-${VERSION}-${ARCH}"
DEST="${PKG}/${NAME}"
mkdir -p "${DEST}"
cp -a "${STAGE}/usr" "${DEST}/usr"
install -m 0755 "${ROOT}/package/tarball/install.sh" "${DEST}/install.sh"
install -m 0755 "${ROOT}/package/tarball/uninstall.sh" "${DEST}/uninstall.sh"
printf '%s\n' "${VERSION}" > "${DEST}/VERSION"
cp "${ROOT}/README.md" "${DEST}/README.md"

OUT="${ROOT}/dist"
mkdir -p "${OUT}"
TGZ="${OUT}/${NAME}.tar.gz"
# --owner=0 --group=0：解包后就是 root 所有，跟装包一个效果
tar --owner=0 --group=0 --numeric-owner -czf "${TGZ}" -C "${PKG}" "${NAME}"

( cd "${OUT}" && sha256sum "$(basename "${TGZ}")" > "$(basename "${TGZ}").sha256" )

echo
echo "产物：${TGZ}（$(du -h "${TGZ}" | cut -f1)）"
cat "${TGZ}.sha256"
