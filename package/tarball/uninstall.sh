#!/bin/sh
# 可可五笔 Linux 版 · tar.gz 卸载脚本
#
# 用法：sudo ./uninstall.sh
#
# 只删安装时铺进去的文件；用户配置与词库（~/.config/ibus/rime）不动。
set -e

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root：sudo ./uninstall.sh" >&2
    exit 1
fi

echo "移除可可五笔的程序与数据..."
rm -rf /usr/lib/keke-wubi
rm -rf /usr/share/keke-wubi
rm -f  /usr/share/ibus/component/keke.xml
rm -f  /usr/bin/keke-wubi-add-input-source
rm -rf /usr/share/doc/keke-wubi

if command -v ibus >/dev/null 2>&1; then
    ibus write-cache --system >/dev/null 2>&1 || true
fi

cat <<'EOF'

已卸载。
用户配置与词库还在 ~/.config/ibus/rime（内置方案是只读数据，删掉不影响你的自造词）；
想连它一起清掉：rm -rf ~/.config/ibus/rime
EOF
