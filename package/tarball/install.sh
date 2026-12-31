#!/bin/sh
# 可可五笔 Linux 版 · tar.gz 安装脚本（给不入包管理的机器用）
#
# 用法：sudo ./install.sh
#
# 会做的：把 usr/ 下的文件铺到 /usr，刷新 ibus 组件缓存。
# 不会做的：不替你添加输入源、不碰用户配置目录。
set -e

HERE="$(cd "$(dirname "$0")" && pwd)"

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root：sudo ./install.sh" >&2
    exit 1
fi

VERSION="$(cat "${HERE}/VERSION" 2>/dev/null || echo unknown)"

# 依赖粗检：少一个就明确说出来，别装完了打不了字
missing=""
for lib in libglib-2.0.so.0 libnotify.so.4 libopencc.so.1.1 libstdc++.so.6; do
    ldconfig -p 2>/dev/null | grep -q " ${lib}" || missing="${missing} ${lib}"
done
command -v ibus >/dev/null 2>&1 || missing="${missing} ibus"
if [ -n "${missing}" ]; then
    echo "缺少运行时依赖：${missing}" >&2
    echo "请先安装（以 Debian/Ubuntu 为例）：sudo apt install ibus libnotify4 libopencc1.1 libstdc++6" >&2
    exit 1
fi

echo "安装可可五笔 ${VERSION} 到 /usr ..."
# 用 tar 复制而不是 cp -a：保留权限与时间戳，且不会因已有目录出岔子
( cd "${HERE}/usr" && tar cf - . ) | ( cd /usr && tar xf - )

if command -v ibus >/dev/null 2>&1; then
    ibus write-cache --system >/dev/null 2>&1 || true
fi

cat <<'EOF'

装好了。接下来：

  1) 把输入源加进来：keke-wubi-add-input-source
     （或在「设置 → 键盘 → 输入源」里手动添加「汉语（可可五笔）」）
  2) 重启 ibus：ibus restart    （不行就注销重登）
  3) 按 Super+空格 切到可可五笔，敲 ssgt 应出「可可五笔」

用户配置目录：~/.config/ibus/rime
卸载：sudo ./uninstall.sh
EOF
