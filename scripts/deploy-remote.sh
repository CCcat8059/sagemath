#!/usr/bin/env bash
# 在開發機執行：把 origin/main 目前的 commit 部署到正在跑正式服務的部署機（三個專案共用）。
# 用法：scripts/deploy-remote.sh [主機]（預設 $DEPLOY_HOST 或 cccatlab）
# 設定讀 repo 根目錄的 backup-data.conf：DEPLOY_DIR、DEPLOY_SERVICE、DEPLOY_CHECK。

set -euo pipefail

die() {
  echo "錯誤：$*" >&2
  exit 1
}

cd "$(git rev-parse --show-toplevel)"
[[ -f backup-data.conf ]] || die '找不到 backup-data.conf'
DEPLOY_CHECK=''
# shellcheck source=/dev/null
source backup-data.conf
[[ -n ${DEPLOY_DIR:-} && -n ${DEPLOY_SERVICE:-} ]] || die 'backup-data.conf 需要 DEPLOY_DIR 與 DEPLOY_SERVICE'

host=${1:-${DEPLOY_HOST:-cccatlab}}

[[ $(git branch --show-current) == main ]] || die '請在 main 分支上部署。'
[[ -z $(git status --porcelain) ]] || die '有未 commit 的改動。'
git fetch -q origin main
rev=$(git rev-parse HEAD)
[[ $rev == "$(git rev-parse origin/main)" ]] || die '本機 main 與 origin/main 不同，請先 push / pull。'

if [[ -n $DEPLOY_CHECK && ${SKIP_CHECK:-} != 1 ]]; then
  bash -c "$DEPLOY_CHECK"
fi

echo "部署 $(git log -1 --format='%h %s') 到 $host:$DEPLOY_DIR"
ssh "$host" bash -s -- "$DEPLOY_DIR" "$rev" "$DEPLOY_SERVICE" <<'REMOTE'
set -euo pipefail
dir=$1 rev=$2 service=$3
cd "$dir" 2>/dev/null || { echo "錯誤：$dir 不存在，請先完成部署機的第一次設定。" >&2; exit 1; }
if [[ -z $(docker compose ps -q "$service") ]]; then
  echo '錯誤：這台目前沒有在跑正式服務（可能已切換到別台）。要在這台接手請執行 scripts/backup-data.sh pull。' >&2
  exit 1
fi
git fetch -q origin
git checkout -q --detach "$rev"
docker compose up -d --build --wait
echo "完成：$(git log -1 --format='%h %s')"
REMOTE
