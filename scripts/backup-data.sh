#!/usr/bin/env bash
# 部署資料的加密備份與切換（三個專案共用同一份腳本，差異寫在 repo 根目錄的 backup-data.conf）。
#
#   scripts/backup-data.sh push [--restart]  停止服務，把 BACKUP_PATHS 加密推到 backup-data repo 的
#                                            BACKUP_BRANCH 分支；預設保持停止（準備切換），
#                                            --restart 則推完重新啟動（單純備份）。
#   scripts/backup-data.sh pull              取回最新備份並啟動服務；本機原有的檔案改名為
#                                            <名稱>.before-pull-<時間> 保留。
#
# 環境變數：BACKUP_AGE_IDENTITY（預設 ~/.config/age/backup-data.txt）、BACKUP_REPO、BACKUP_WORKDIR。

set -euo pipefail

die() {
  echo "錯誤：$*" >&2
  exit 1
}

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
[[ -f backup-data.conf ]] || die "找不到 $root/backup-data.conf"
BACKUP_REQUIRED=()
BACKUP_EXCLUDES=()
# shellcheck source=/dev/null
source backup-data.conf
[[ -n ${BACKUP_BRANCH:-} && ${#BACKUP_PATHS[@]} -gt 0 ]] || die 'backup-data.conf 需要 BACKUP_BRANCH 與 BACKUP_PATHS'
for p in "${BACKUP_PATHS[@]}"; do
  [[ $p != */* ]] || die "BACKUP_PATHS 只能是 repo 根目錄下的名稱：$p"
done

identity=${BACKUP_AGE_IDENTITY:-$HOME/.config/age/backup-data.txt}
repo_url=${BACKUP_REPO:-$(git remote get-url origin | sed -E 's#[^/:]+$#backup-data.git#')}
work=${BACKUP_WORKDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/backup-data/$BACKUP_BRANCH}
archive=$BACKUP_BRANCH.tar.gz.age
tar_image=alpine:3.22

command -v age >/dev/null || die '找不到 age，請先安裝。'
[[ -f $identity ]] || die "找不到 age 金鑰 $identity（產生：age-keygen -o $identity，再複製到每台部署機）"

prepare_backup_repo() {
  if [[ ! -d $work/.git ]]; then
    mkdir -p "$work"
    git -C "$work" init -q
    git -C "$work" remote add origin "$repo_url"
  fi
  if git -C "$work" ls-remote --exit-code --heads origin "$BACKUP_BRANCH" >/dev/null; then
    git -C "$work" fetch -q origin "$BACKUP_BRANCH"
    git -C "$work" checkout -q -B "$BACKUP_BRANCH" FETCH_HEAD
    git -C "$work" reset -q --hard FETCH_HEAD
  else
    git -C "$work" checkout -q --orphan "$BACKUP_BRANCH" 2>/dev/null || true
  fi
}

push() {
  local restart=0
  [[ ${1:-} == --restart ]] && restart=1
  for p in "${BACKUP_REQUIRED[@]}"; do
    [[ -e $p ]] || die "這裡沒有正式資料：$root/$p（這台可能不是部署機）"
  done

  prepare_backup_repo
  echo '停止服務…'
  docker compose down

  local present=() excludes=() p
  for p in "${BACKUP_PATHS[@]}"; do
    [[ -e $p ]] && present+=("$p")
  done
  for p in "${BACKUP_EXCLUDES[@]}"; do
    excludes+=("--exclude=$p")
  done

  echo "打包並加密：${present[*]}"
  docker run --rm -v "$root:/src:ro" "$tar_image" \
    tar -C /src -czf - "${excludes[@]}" "${present[@]}" |
    age -r "$(age-keygen -y "$identity")" -o "$work/$archive.tmp"
  mv "$work/$archive.tmp" "$work/$archive"

  local stamp
  stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  printf 'host=%s\ntime=%s\napp_commit=%s\n' "$(hostname)" "$stamp" "$(git rev-parse --short HEAD)" >"$work/MANIFEST"
  git -C "$work" add "$archive" MANIFEST
  git -C "$work" commit -q -m "$BACKUP_BRANCH: $(hostname) $stamp"
  git -C "$work" push -q -u origin "$BACKUP_BRANCH"
  echo "已推送到 $repo_url（分支 $BACKUP_BRANCH）"

  if ((restart)); then
    docker compose up -d --wait
    echo '服務已重新啟動。'
  else
    echo '服務保持停止。到新的部署機執行 scripts/backup-data.sh pull 接手；要在這台繼續跑則執行 docker compose up -d。'
  fi
}

pull() {
  prepare_backup_repo
  [[ -f $work/$archive ]] || die "backup-data 的 $BACKUP_BRANCH 分支還沒有備份"
  echo '取回的備份：'
  sed 's/^/  /' "$work/MANIFEST"

  docker compose down 2>/dev/null || true

  local stamp staging p
  stamp=$(date +%Y%m%d-%H%M%S)
  staging="$root/.restore-$stamp"
  mkdir "$staging"
  age -d -i "$identity" "$work/$archive" |
    docker run --rm -i -v "$staging:/dst" "$tar_image" tar -C /dst -xzpf -

  # 部分目錄屬於 root 或容器內的使用者，搬移也在容器內以 root 執行。
  # shellcheck disable=SC2016
  docker run --rm -v "$root:/r" -w /r "$tar_image" sh -euc '
    stamp=$1 staging=$2
    shift 2
    for p in "$@"; do
      if [ -e "$p" ]; then
        mv "$p" "$p.before-pull-$stamp"
        echo "原本的 $p 已改名為 $p.before-pull-$stamp"
      fi
      if [ -e "$staging/$p" ]; then mv "$staging/$p" "$p"; fi
    done
    rmdir "$staging"
  ' sh "$stamp" "${staging##*/}" "${BACKUP_PATHS[@]}"

  echo '啟動服務…'
  docker compose up -d --build --wait
  echo "完成，目前版本 $(git rev-parse --short HEAD)。"
}

case ${1:-} in
push) push "${2:-}" ;;
pull) pull ;;
*) die '用法：scripts/backup-data.sh push [--restart] | pull' ;;
esac
