#!/usr/bin/env bash
#
# 把可可五笔配置仓库（KeKeWubi/Rime-KeKeWuBi）按 data/keke/SOURCE 里锁定的提交
# 同步到 data/keke。锁定提交是为了「同一个 tag 装出来的包永远一致」——
# 与 Windows 版 keke-data.lock、macOS 版 data/keke/SOURCE 同一个思路。
#
# 用法：
#   tools/keke-sync.sh                 # 按 SOURCE 里的 commit
#   tools/keke-sync.sh <sha|branch>    # 临时试别的版本（不会改 SOURCE）
#
# 注意：必须关掉换行转换。词库一旦被转成 CRLF，lua/keke_fuzzy_z_*.idx 头部那串
# 「词库全字节哈希」立刻失配，` 引导的生僻字会静默失效。Linux 上默认不转换，
# 但 clone 参数照样显式写出来，免得哪天在别的机器上跑。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEKE_DIR="${ROOT}/data/keke"
SOURCE="${KEKE_DIR}/SOURCE"

[[ -f "${SOURCE}" ]] || { echo "缺少 ${SOURCE}" >&2; exit 1; }

repo="$(sed -n 's/^repo=//p' "${SOURCE}" | head -1)"
commit="$(sed -n 's/^commit=//p' "${SOURCE}" | head -1)"
ref="${1:-${commit}}"

[[ -n "${repo}" && -n "${ref}" ]] || { echo "SOURCE 里缺 repo= 或 commit=" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

echo "同步 ${repo} @ ${ref}"
git -c core.autocrlf=false clone --quiet "${repo}" "${tmp}/src"
git -C "${tmp}/src" -c core.autocrlf=false checkout --quiet -f "${ref}"
sha="$(git -C "${tmp}/src" rev-parse HEAD)"
echo "实际提交：${sha}"

# 清旧快照，但保留 SOURCE 本身
find "${KEKE_DIR}" -mindepth 1 -maxdepth 1 ! -name SOURCE -exec rm -rf {} +

# 只排除仓库元数据、CI、作者侧脚本与文档；其余整树照搬，配置仓库以后新增目录会自动进来
(cd "${tmp}/src" && tar \
    --exclude=./.git --exclude=./.github \
    --exclude=./.gitattributes --exclude=./.gitignore \
    --exclude=./tools \
    -cf - .) | (cd "${KEKE_DIR}" && tar xf -)

# 自检：方案、词库、lua、图标缺一不可
for need in \
    keke_wubi_86.schema.yaml keke_wubi_98.schema.yaml keke_wubi_nc.schema.yaml \
    keke_wubi_pinyin.schema.yaml keke_wubi_pinyin.dict.yaml \
    keke_wubi_dict/keke_wubi_86_common.dict.yaml \
    lua/keke_wubi_fuzzy_z.lua lua/keke_fuzzy_z_86.idx \
    img; do
    [[ -e "${KEKE_DIR}/${need}" ]] || { echo "同步后缺 ${need}" >&2; exit 1; }
done

if [[ -z "${1:-}" ]]; then
    cat > "${SOURCE}" <<EOF
# 可可五笔配置的来源与锁定版本（tools/keke-sync.sh 按这里同步）
# 与 Windows/macOS 版同步到同一提交，四个平台装出来的方案/词库字节一致。
repo=${repo}
commit=${sha}
EOF
    echo "已写回 ${SOURCE}"
fi

echo "完成：$(cd "${KEKE_DIR}" && ls *.schema.yaml | tr '\n' ' ')"
