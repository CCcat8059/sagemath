#!/usr/bin/env bash
# 部署資料的加密備份與切換（三個專案共用同一份腳本，差異寫在 repo 根目錄的 backup-data.conf）。
#
#   scripts/backup-data.sh push [--restart]  停止服務並推送備份；預設保持停止（準備切換），
#                                            --restart 則推完重新啟動。
#   scripts/backup-data.sh pull              取回最新備份並啟動服務；本機原有的檔案改名為
#                                            <名稱>.before-pull-<時間> 保留。
#   scripts/backup-data.sh snapshot          不停機推送一次備份（內容與上次相同則略過）。
#   scripts/backup-data.sh auto              排程用：服務執行中且內容有改動時，等改動後安靜
#                                            BACKUP_QUIET_MINUTES 分鐘，或第一個未推送的改動已超過
#                                            24 小時，才不停機推送。
#   scripts/backup-data.sh install-timer     安裝並啟用本 repo 的 systemd user timer（每 10 分鐘 auto）。
#   scripts/backup-data.sh uninstall-timer   停用本 repo 的 timer。
#
# SQLite 檔（BACKUP_SQLITE）以 backup API 線上複製，服務不需停止也能取得一致快照。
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
BACKUP_SQLITE=()
BACKUP_QUIET_MINUTES=30
# shellcheck source=/dev/null
source backup-data.conf
[[ -n ${BACKUP_BRANCH:-} && ${#BACKUP_PATHS[@]} -gt 0 ]] || die 'backup-data.conf 需要 BACKUP_BRANCH 與 BACKUP_PATHS'
for p in "${BACKUP_PATHS[@]}"; do
  [[ $p != */* ]] || die "BACKUP_PATHS 只能是 repo 根目錄下的名稱：$p"
done

identity=${BACKUP_AGE_IDENTITY:-$HOME/.config/age/backup-data.txt}
repo_url=${BACKUP_REPO:-$(git remote get-url origin | sed -E 's#[^/:]+$#backup-data.git#')}
work=${BACKUP_WORKDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/backup-data/$BACKUP_BRANCH}
state_file=${XDG_STATE_HOME:-$HOME/.local/state}/backup-data/$BACKUP_BRANCH.pending
archive=$BACKUP_BRANCH.tar.gz.age
tar_image=alpine:3.22
sqlite_image=python:3.12-alpine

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

# 推送前確認遠端的最新備份就是這台上次推送或 pull 的那一版；若別台已推送較新的備份
# （代表已切換部署機），拒絕推送，避免舊資料覆蓋新資料。
ensure_latest_base() {
  if [[ ! -d $work/.git ]]; then
    prepare_backup_repo
    return
  fi
  git -C "$work" ls-remote --exit-code --heads origin "$BACKUP_BRANCH" >/dev/null || return 0
  git -C "$work" fetch -q origin "$BACKUP_BRANCH"
  if [[ $(git -C "$work" rev-parse -q --verify HEAD || true) != "$(git -C "$work" rev-parse FETCH_HEAD)" ]]; then
    echo "遠端的最新備份不是這台上次推送或取回的版本：" >&2
    git -C "$work" show FETCH_HEAD:MANIFEST | sed 's/^/  /' >&2
    die "其他機器可能已接手。若要以這台為準，先執行 scripts/backup-data.sh pull 取回最新資料。"
  fi
}

require_data() {
  for p in "${BACKUP_REQUIRED[@]}"; do
    [[ -e $p ]] || die "這裡沒有正式資料：$root/$p（這台可能不是部署機）"
  done
}

service_running() {
  [[ -n ${DEPLOY_SERVICE:-} && -n $(docker compose ps -q "$DEPLOY_SERVICE" 2>/dev/null) ]]
}

# 在 $1 建立明文快照：一般檔案原樣複製（保留擁有者），SQLite 用 backup API 複製。
build_snapshot() {
  local staging=$1 present=() excludes=() p db owner
  for p in "${BACKUP_PATHS[@]}"; do
    [[ -e $p ]] && present+=("$p")
  done
  for p in "${BACKUP_EXCLUDES[@]}"; do
    excludes+=("--exclude=$p")
  done
  for db in "${BACKUP_SQLITE[@]}"; do
    excludes+=("--exclude=$db" "--exclude=$db-wal" "--exclude=$db-shm" "--exclude=$db-journal")
  done
  # shellcheck disable=SC2016
  docker run --rm -v "$root:/src:ro" -v "$staging:/dst" "$tar_image" \
    sh -euc 'tar -C /src -cf - "$@" | tar -C /dst -xpf -' sh "${excludes[@]}" "${present[@]}"

  for db in "${BACKUP_SQLITE[@]}"; do
    [[ -f $db ]] || continue
    owner=$(stat -c %u:%g "$db")
    docker run --rm --user "$owner" -v "$root:/src" -v "$staging:/dst" "$sqlite_image" python -c '
import sqlite3, sys
src = sqlite3.connect(f"file:/src/{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(f"/dst/{sys.argv[1]}")
src.backup(dst)
dst.execute("PRAGMA journal_mode=DELETE")
dst.close()
src.close()
' "$db"
  done
}

snapshot_hash() {
  docker run --rm -v "$1:/s:ro" -w /s "$tar_image" \
    sh -c 'find . -type f | LC_ALL=C sort | xargs -r sha256sum | sha256sum | cut -d" " -f1'
}

remove_staging() {
  [[ -n $1 && $1 == "$work.staging/"* ]] || die "拒絕刪除非暫存目錄：$1"
  docker run --rm -v "$work.staging:/p" "$tar_image" rm -rf "/p/${1##*/}"
}

pushed_hash() {
  sed -n 's/^content_hash=//p' "$work/MANIFEST" 2>/dev/null || true
}

# 把 $1 的快照加密後 commit 並 push。
publish_snapshot() {
  local staging=$1 hash=$2 stamp
  # shellcheck disable=SC2016
  docker run --rm -v "$staging:/s:ro" -w /s "$tar_image" sh -c 'tar -czf - $(ls -A)' |
    age -r "$(age-keygen -y "$identity")" -o "$work/$archive.tmp"
  mv "$work/$archive.tmp" "$work/$archive"
  stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  printf 'host=%s\ntime=%s\napp_commit=%s\ncontent_hash=%s\n' \
    "$(hostname)" "$stamp" "$(git rev-parse --short HEAD)" "$hash" >"$work/MANIFEST"
  git -C "$work" add "$archive" MANIFEST
  git -C "$work" commit -q -m "$BACKUP_BRANCH: $(hostname) $stamp"
  git -C "$work" push -q -u origin "$BACKUP_BRANCH"
  rm -f "$state_file"
  echo "已推送到 $repo_url（分支 $BACKUP_BRANCH）"
}

cleanup_staging=''
trap '[[ -z $cleanup_staging ]] || remove_staging "$cleanup_staging"' EXIT

new_staging() {
  mkdir -p "$work.staging"
  mktemp -d "$work.staging/XXXXXX"
}

push() {
  local restart=0 staging hash
  [[ ${1:-} == --restart ]] && restart=1
  require_data
  ensure_latest_base
  echo '停止服務…'
  docker compose down

  staging=$(new_staging)
  cleanup_staging=$staging
  build_snapshot "$staging"
  hash=$(snapshot_hash "$staging")
  publish_snapshot "$staging" "$hash"

  if ((restart)); then
    docker compose up -d --wait
    echo '服務已重新啟動。'
  else
    echo '服務保持停止。到新的部署機執行 scripts/backup-data.sh pull 接手；要在這台繼續跑則執行 docker compose up -d。'
  fi
}

# 不停機備份。$1=force 時只要內容有變就推；否則依 auto 的安靜時間規則。
online_backup() {
  local mode=$1 staging hash now seen_hash seen_at first_at
  require_data
  [[ -d $work/.git ]] || prepare_backup_repo
  staging=$(new_staging)
  cleanup_staging=$staging
  build_snapshot "$staging"
  hash=$(snapshot_hash "$staging")

  if [[ $hash == "$(pushed_hash)" ]]; then
    rm -f "$state_file"
    echo '內容與上次推送相同，略過。'
    return
  fi

  if [[ $mode != force ]]; then
    now=$(date +%s)
    seen_hash='' seen_at=$now first_at=$now
    # shellcheck disable=SC1090
    [[ -f $state_file ]] && source "$state_file"
    if [[ $seen_hash != "$hash" ]]; then
      mkdir -p "$(dirname "$state_file")"
      printf 'seen_hash=%s\nseen_at=%s\nfirst_at=%s\n' "$hash" "$now" "$first_at" >"$state_file"
      seen_at=$now
    fi
    if ((now - seen_at < BACKUP_QUIET_MINUTES * 60 && now - first_at < 86400)); then
      echo "有未推送的改動，等待安靜 ${BACKUP_QUIET_MINUTES} 分鐘（目前 $(((now - seen_at) / 60)) 分鐘）。"
      return
    fi
  fi

  ensure_latest_base
  publish_snapshot "$staging" "$hash"
}

auto() {
  if ! service_running; then
    echo "這台沒有在跑 ${DEPLOY_SERVICE:-服務}，略過。"
    return
  fi
  online_backup auto
}

pull() {
  prepare_backup_repo
  [[ -f $work/$archive ]] || die "backup-data 的 $BACKUP_BRANCH 分支還沒有備份"
  echo '取回的備份：'
  sed 's/^/  /' "$work/MANIFEST"

  docker compose down 2>/dev/null || true

  local stamp staging names=("${BACKUP_PATHS[@]}") db
  for db in "${BACKUP_SQLITE[@]}"; do
    [[ $db == */* ]] || names+=("$db-wal" "$db-shm" "$db-journal")
  done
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
    rm -rf "$staging"
  ' sh "$stamp" "${staging##*/}" "${names[@]}"

  echo '啟動服務…'
  docker compose up -d --build --wait
  echo "完成，目前版本 $(git rev-parse --short HEAD)。"
}

unit_dir=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user

install_timer() {
  mkdir -p "$unit_dir"
  cat >"$unit_dir/backup-data@.service" <<'UNIT'
[Unit]
Description=backup-data 自動備份（%f）
After=docker.service

[Service]
Type=oneshot
ExecStart=/usr/bin/env bash %f/scripts/backup-data.sh auto
UNIT
  cat >"$unit_dir/backup-data@.timer" <<'UNIT'
[Unit]
Description=backup-data 自動備份排程（%f）

[Timer]
OnCalendar=*:0/10
RandomizedDelaySec=60

[Install]
WantedBy=timers.target
UNIT
  systemctl --user daemon-reload
  local instance
  instance=$(systemd-escape --path "$root")
  systemctl --user enable --now "backup-data@$instance.timer"
  echo "已啟用 backup-data@$instance.timer"
  echo "查看紀錄：journalctl --user -u 'backup-data@$instance.service'"
}

uninstall_timer() {
  local instance
  instance=$(systemd-escape --path "$root")
  systemctl --user disable --now "backup-data@$instance.timer"
  echo "已停用 backup-data@$instance.timer"
}

case ${1:-} in
push) push "${2:-}" ;;
pull) pull ;;
snapshot) online_backup force ;;
auto) auto ;;
install-timer) install_timer ;;
uninstall-timer) uninstall_timer ;;
*) die '用法：scripts/backup-data.sh push [--restart] | pull | snapshot | auto | install-timer | uninstall-timer' ;;
esac
