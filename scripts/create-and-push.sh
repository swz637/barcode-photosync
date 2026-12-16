#!/usr/bin/env bash
# 一键创建 GitHub 仓库并推送当前仓库内容
#
# 用法：
#   export GITHUB_TOKEN=ghp_xxxxxxxx      # 需要 repo 权限的 classic token
#   bash scripts/create-and-push.sh
#
# 可选环境变量：
#   REPO_NAME  默认 barcode-photosync
#   VISIBILITY  public | private，默认 public
#   GH_USER    留空则自动从 API 查询当前 token 所属账号

set -euo pipefail

REPO_NAME="${REPO_NAME:-barcode-photosync}"
VISIBILITY="${VISIBILITY:-public}"

if [ -z "${GITHUB_TOKEN:-}" ]; then
  echo "错误：未设置 GITHUB_TOKEN 环境变量" >&2
  exit 1
fi

cd "$(dirname "$0")/.."

API="https://api.github.com"
AUTH_HEADER="Authorization: Bearer ${GITHUB_TOKEN}"
ACCEPT_HEADER="Accept: application/vnd.github+json"

echo "==> 校验 token"
GH_USER="${GH_USER:-$(curl -sS -H "$AUTH_HEADER" "$API/user" | sed -n 's/.*"login": *"\([^"]*\)".*/\1/p' | head -1)}"
if [ -z "$GH_USER" ]; then
  echo "错误：token 无效或已过期" >&2
  exit 1
fi
echo "    账号：$GH_USER"

echo "==> 创建仓库 ${GH_USER}/${REPO_NAME}（${VISIBILITY}）"
HTTP_CODE=$(curl -sS -o /tmp/gh_create_resp.json -w '%{http_code}' \
  -X POST "$API/user/repos" \
  -H "$AUTH_HEADER" -H "$ACCEPT_HEADER" \
  -d "{\"name\":\"${REPO_NAME}\",\"private\":$([ "$VISIBILITY" = "private" ] && echo true || echo false),\"description\":\"iOS 条码扫码 + 局域网照片同步（需求文档）\",\"has_issues\":true,\"has_wiki\":false}")

if [ "$HTTP_CODE" = "201" ]; then
  echo "    创建成功"
elif [ "$HTTP_CODE" = "422" ]; then
  echo "    仓库已存在，直接推送"
else
  echo "    创建失败（HTTP $HTTP_CODE）：" >&2
  cat /tmp/gh_create_resp.json >&2
  exit 1
fi

REMOTE_URL="https://${GITHUB_TOKEN}@github.com/${GH_USER}/${REPO_NAME}.git"
CLEAN_URL="https://github.com/${GH_USER}/${REPO_NAME}.git"

echo "==> 配置远端并推送"
git remote remove origin 2>/dev/null || true
git remote add origin "$REMOTE_URL"
git push -u origin main
git remote set-url origin "$CLEAN_URL"   # 推送完成后移除 URL 中的 token，避免明文残留

echo
echo "完成：$CLEAN_URL"
