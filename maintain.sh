#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./maintain.sh --daily | --install-cron | --remove-cron'; }
[[ $# == 1 ]] || bad_args
case $1 in --help) usage; exit 0;; --daily|--install-cron|--remove-cron) ;; *) bad_args;; esac
load_env
mkdir -p "$ROOT/out"
if [[ $1 != --daily ]]; then
    need crontab
    if (( EUID == 0 )) && [[ $ROOT != /opt/* ]]; then
        die 'root 的 cron 请从 root 管理的 /opt 项目安装'
    fi
    [[ $ROOT != *"'"* && $ROOT != *%* && $ROOT != *$'\n'* && $ROOT != *$'\r'* ]] || die '项目路径含 cron 不支持的字符'
    begin="# BEGIN LOGOPS $ROOT"
    end="# END LOGOPS $ROOT"
    current=$(mktemp)
    next=$(mktemp)
    stderr=$(mktemp)
    trap 'rm -f -- "$current" "$next" "$stderr"' EXIT
    if ! LC_ALL=C crontab -l >"$current" 2>"$stderr"; then
        grep -q '^no crontab for ' "$stderr" || die "读取 crontab 失败：$(<"$stderr")"
    fi
    awk -v start="$begin" -v end="$end" '$0==start{skip=1;next} $0==end{skip=0;next} !skip' "$current" > "$next"
    if [[ $1 == --install-cron ]]; then
        docker info >/dev/null || die '当前账号无法访问 Docker，请使用具有 Docker 权限的账号'
        { echo "$begin"; sed "s|@ROOT@|${ROOT//&/\\&}|g" "$ROOT/conf/logops.cron"; echo "$end"; } >>"$next"
    fi
    crontab "$next"
    log 'crontab 已更新'
    exit
fi
exec 7>"$ROOT/out/.daily.lock"
flock -n 7 || die '日报任务正在运行'
today=$(date +%F)
yesterday=$(date -d yesterday +%F)
input=$ROOT/$LOG_PATH
# 若提供按日归档的业务日志则优先消费昨天；样例文件用于离线演示。
if [[ -f $ROOT/data/logs/access-$yesterday.log ]]; then input=$ROOT/data/logs/access-$yesterday.log; fi
"$ROOT/analyze.sh" --log "$input" --top 10 --out "$ROOT/out"
exec 8>"$ROOT/out/.publish.lock"
flock -s 8
reports=$ROOT/out/archive
clogs=$ROOT/out/container-logs
mkdir -p "$reports/$today" "$clogs/$yesterday"
cp -- "$ROOT/out/report.md" "$ROOT/out/summary.csv" "$reports/$today/"
"$ROOT/tools/db.sh" sync --file "$reports/$today/summary.csv"
flock -u 8
tmp=$(mktemp -d "$clogs/.logs.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
for service in web db; do
    dest=$clogs/$yesterday/$service.log
    if [[ ! -f $dest ]]; then
        dc logs --no-color --no-log-prefix --since "$(date -d "$yesterday 00:00" -Iseconds)" \
            --until "$(date -d "$today 00:00" -Iseconds)" "$service" >"$tmp/$service.log" 2>&1
        mv -- "$tmp/$service.log" "$dest"
    fi
done
prune() {
    local base=$1 cutoff=$2 entry name
    for entry in "$base"/*; do
        [[ -d $entry && ! -L $entry ]] || continue
        name=${entry##*/}
        if [[ $name =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ && $name < $cutoff ]]; then
            rm -rf -- "$entry"
            log "清理 $entry"
        fi
    done
}
prune "$reports" "$(date -d '6 days ago' +%F)"
prune "$clogs" "$(date -d '7 days ago' +%F)"
log '日报和容器日志归档完成'
