#!/usr/bin/env bash
#
# 拼装随包分发的 Rime 共享数据目录。
#
# 用法：tools/keke-bundle.sh <目标目录>        # 通常由 package/build-deb.sh 调用
#
# 输入：
#   data/shared/*.yaml  prelude 基础配置（key_bindings / punctuation / symbols）
#                       + 可可五笔基础配置 default.yaml + IBus 前端配置 keke_rime.yaml
#   data/keke/**        可可五笔配置仓库快照（方案、词库、lua、img）
#
# 输出：<目标目录> 就是一个可以直接当 librime shared_data_dir 用的目录。
#
# 做四件事：
#   1) 基础配置铺进去
#   2) 可可配置整树照搬（黑名单式，配置仓库新增目录会自动进包）
#   3) 白名单清理：只允许 keke_wubi_ 前缀的方案与词典，其它平台专用补丁一律删除
#   4) 自检：关键文件都在、方案清单里没有别人的方案
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${1:?用法: keke-bundle.sh <目标目录>}"

SHARED="${ROOT}/data/shared"
KEKE="${ROOT}/data/keke"

[[ -d "${SHARED}" ]] || { echo "缺少 data/shared" >&2; exit 1; }
[[ -d "${KEKE}" ]] || { echo "缺少 data/keke" >&2; exit 1; }

mkdir -p "${DEST}"

# 1) 基础配置 ---------------------------------------------------------------
cp "${SHARED}"/*.yaml "${DEST}"/

# 2) 可可配置 ---------------------------------------------------------------
#    不进包的：快照说明、说明文档、其它平台的 custom 补丁（weasel / squirrel）
for item in "${KEKE}"/*; do
    base="$(basename "${item}")"
    case "${base}" in
        SOURCE|README.md|LICENSE|weasel.custom.yaml|squirrel.custom.yaml) continue ;;
    esac
    cp -R "${item}" "${DEST}/"
done

# 3) 清理 -------------------------------------------------------------------
#    上游 prelude 的方案与词典一份都不要（本仓库本来只有 prelude 的 4 份 yaml，
#    但用户若手工往 data/ 里丢过东西，这里兜底清掉）
for f in "${DEST}"/*.schema.yaml; do
    case "$(basename "${f}")" in
        keke_wubi_*) ;;
        *) echo "删除非可可方案：$(basename "${f}")"; rm -f "${f}" ;;
    esac
done
for f in "${DEST}"/*.dict.yaml; do
    case "$(basename "${f}")" in
        keke_wubi_*) ;;
        *) echo "删除非可可词典：$(basename "${f}")"; rm -f "${f}" ;;
    esac
done
# custom 补丁不随包：补丁内容已经写进 default.yaml / keke_rime.yaml 本体
rm -f "${DEST}"/*.custom.yaml

# 4) 自检 -------------------------------------------------------------------
failed=0
for need in \
    default.yaml keke_rime.yaml key_bindings.yaml punctuation.yaml symbols.yaml \
    keke_wubi_86.schema.yaml keke_wubi_98.schema.yaml keke_wubi_nc.schema.yaml \
    keke_wubi_pinyin.schema.yaml \
    keke_wubi_dict/keke_wubi_86_common.dict.yaml \
    lua/keke_wubi_fuzzy_z.lua lua/keke_fuzzy_z_86.idx; do
    if [[ ! -e "${DEST}/${need}" ]]; then
        echo "缺少文件：${need}" >&2
        failed=1
    fi
done

leftover="$(cd "${DEST}" && ls *.schema.yaml 2>/dev/null | grep -v '^keke_wubi_' || true)"
if [[ -n "${leftover}" ]]; then
    echo "仍有非可可方案：${leftover}" >&2
    failed=1
fi

schema_list="$(grep -A4 '^schema_list:' "${DEST}/default.yaml" | grep -o 'keke_wubi_[a-z0-9]*' | tr '\n' ' ')"
if [[ "${schema_list}" != *"keke_wubi_86"* ]]; then
    echo "default.yaml 的 schema_list 里没有 keke_wubi_86" >&2
    failed=1
fi

[[ ${failed} -eq 0 ]] || exit 1

echo "数据目录就绪（$(du -sh "${DEST}" | cut -f1)）：$(cd "${DEST}" && ls *.schema.yaml | tr '\n' ' ')"
