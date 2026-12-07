#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
用法:
  ./scripts/publish-plugin.sh <path/to/plugin.xjplugin> [选项]

选项:
  --author <名称>       展示作者名（默认: ZyphrZero）
  --homepage <HTTPS>    插件主页地址（可选）
  --tag <ReleaseTag>    GitHub Release 标签（默认: <id>-v<version>）
  --repo <owner/repo>   目标 GitHub 仓库（默认: ZyphrZero/xiaoji-plugin-index）
  --tool <path>         xiaoji-plugin 可执行文件路径（默认自动探测主仓库构建产物）
  --dry-run             仅在本地生成并严格校验 v1/index.json 候选内容，不上传 Release、不改写文件
  -h, --help            显示帮助

注意:
  仅用于发布对外开放的插件；内部/受限插件切勿写入本公开索引仓库。
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 2
fi

PACKAGE_PATH=""
AUTHOR="ZyphrZero"
HOMEPAGE=""
TAG=""
REPO="ZyphrZero/xiaoji-plugin-index"
TOOL="${XIAOJI_PLUGIN_TOOL:-}"
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --author)
      AUTHOR="${2:?缺少 --author 参数}"
      shift 2
      ;;
    --homepage)
      HOMEPAGE="${2:?缺少 --homepage 参数}"
      shift 2
      ;;
    --tag)
      TAG="${2:?缺少 --tag 参数}"
      shift 2
      ;;
    --repo)
      REPO="${2:?缺少 --repo 参数}"
      shift 2
      ;;
    --tool)
      TOOL="${2:?缺少 --tool 参数}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -*)
      echo "未知选项: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [[ -n "$PACKAGE_PATH" ]]; then
        echo "一次只能指定一个 .xjplugin 包路径" >&2
        exit 2
      fi
      PACKAGE_PATH="$1"
      shift
      ;;
  esac
done

if [[ -z "$PACKAGE_PATH" || ! -f "$PACKAGE_PATH" ]]; then
  echo "找不到插件包文件: ${PACKAGE_PATH:-<未提供>}" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INDEX_FILE="$REPO_ROOT/v1/index.json"

if [[ -z "$TOOL" ]]; then
  for candidate in \
    "/e/xiao-ji-auto-key-rust-refactor/target/release/xiaoji-plugin.exe" \
    "/e/xiao-ji-auto-key-rust-refactor/target/debug/xiaoji-plugin.exe" \
    "$(command -v xiaoji-plugin 2>/dev/null || true)"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      TOOL="$candidate"
      break
    fi
  done
fi

if [[ -z "$TOOL" || ! -x "$TOOL" ]]; then
  echo "未找到 xiaoji-plugin 工具，请先在主仓库执行: cargo build --release --locked -p xiaoji-plugin-tool --bin xiaoji-plugin，或通过 --tool 指定路径。" >&2
  exit 2
fi

PYTHON_BIN=""
for candidate in python3 python "/c/Espressif/tools/python/python"; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "import sys" >/dev/null 2>&1; then
    PYTHON_BIN="$candidate"
    break
  fi
done
if [[ -z "$PYTHON_BIN" ]]; then
  echo "未找到可用的 python3 / python，无法合并 JSON 索引。" >&2
  exit 2
fi

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

META="$("$PYTHON_BIN" - "$PACKAGE_PATH" "$INDEX_FILE" <<'PY'
import json
import sys
import zipfile

pkg_path, index_path = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(pkg_path, "r") as zf:
    manifest = json.loads(zf.read("manifest.json").decode("utf-8"))

pid = manifest["id"]
version = manifest["version"]
name = manifest["name"]

with open(index_path, "rb") as f:
    index_doc = json.loads(f.read().decode("utf-8"))

exists = any(p.get("id", "").lower() == pid.lower() for p in index_doc.get("plugins", []))
print(f"{pid}\t{version}\t{1 if exists else 0}\t{name}")
PY
)"

IFS=$'\t' read -r PLUGIN_ID PLUGIN_VERSION PLUGIN_EXISTS PLUGIN_NAME <<< "$META"
PLUGIN_NAME="${PLUGIN_NAME%$'\r'}"

if [[ -z "$TAG" ]]; then
  TAG="${PLUGIN_ID}-v${PLUGIN_VERSION}"
fi

ASSET_NAME="${PLUGIN_ID}-${PLUGIN_VERSION}.xjplugin"
STAGED_ASSET="$WORK_DIR/$ASSET_NAME"
cp "$PACKAGE_PATH" "$STAGED_ASSET"

ASSET_URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET_NAME}"

ENTRY_ARGS=("$STAGED_ASSET" --url "$ASSET_URL" --author "$AUTHOR")
if [[ -n "$HOMEPAGE" ]]; then
  ENTRY_ARGS+=(--homepage "$HOMEPAGE")
fi
if [[ "$PLUGIN_EXISTS" == "1" ]]; then
  ENTRY_ARGS+=(--release-only)
fi

ENTRY_JSON="$WORK_DIR/entry.json"
"$TOOL" index entry "${ENTRY_ARGS[@]}" > "$ENTRY_JSON"

CANDIDATE_INDEX="$WORK_DIR/index.json"
"$PYTHON_BIN" - "$INDEX_FILE" "$ENTRY_JSON" "$CANDIDATE_INDEX" "$PLUGIN_ID" "$PLUGIN_EXISTS" <<'PY'
import json
import sys

index_path, entry_path, out_path, pid, exists_flag = sys.argv[1:6]
with open(index_path, "rb") as f:
    doc = json.loads(f.read().decode("utf-8"))
with open(entry_path, "rb") as f:
    entry = json.loads(f.read().decode("utf-8"))

if exists_flag == "1":
    for plugin in doc["plugins"]:
        if plugin["id"].lower() == pid.lower():
            if any(r["version"] == entry["version"] for r in plugin["releases"]):
                sys.exit(f"索引中已存在 {pid}@{entry['version']}，禁止覆盖已登记版本。")
            plugin["releases"].insert(0, entry)
            break
else:
    doc["plugins"].append(entry)

with open(out_path, "wb") as f:
    f.write((json.dumps(doc, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
PY

"$TOOL" index check "$CANDIDATE_INDEX" --package "$STAGED_ASSET"

echo "本地严格校验通过:"
echo "  插件: ${PLUGIN_NAME} (${PLUGIN_ID}@${PLUGIN_VERSION})"
echo "  标签: ${TAG}"
echo "  地址: ${ASSET_URL}"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "--- [dry-run] 候选 v1/index.json 差异 ---"
  diff -u "$INDEX_FILE" "$CANDIDATE_INDEX" || true
  exit 0
fi

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$STAGED_ASSET" --repo "$REPO"
else
  gh release create "$TAG" "$STAGED_ASSET" \
    --repo "$REPO" \
    --title "${PLUGIN_NAME} v${PLUGIN_VERSION}" \
    --notes "发布 ${PLUGIN_NAME} (\`${PLUGIN_ID}\`) v${PLUGIN_VERSION}。"
fi

cp "$CANDIDATE_INDEX" "$INDEX_FILE"
"$TOOL" index check "$INDEX_FILE" --package "$STAGED_ASSET"

echo "已上传 Release 资产并更新 v1/index.json。接下来请确认 git diff 后提交推送:"
echo "  git -C \"$REPO_ROOT\" add v1/index.json && git -C \"$REPO_ROOT\" commit -m \"feat(index): publish ${PLUGIN_ID} v${PLUGIN_VERSION}\" && git -C \"$REPO_ROOT\" push"
