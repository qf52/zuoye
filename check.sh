#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./check.sh [--disk N] [--mem N]'; }
disk_override=''
mem_override=''
while (( $# )); do
    case $1 in
        --help) usage; exit 0;;
        --disk|--mem)
            [[ $# -ge 2 && $2 =~ ^(0|[1-9][0-9]?|100)$ ]] || bad_args
            if [[ $1 == --disk ]]; then disk_override=$2; else mem_override=$2; fi
            shift 2;;
        *) bad_args;;
    esac
done
load_env
disk=${disk_override:-$DISK_LIMIT}
mem=${mem_override:-$MEM_LIMIT}
[[ $disk =~ ^(0|[1-9][0-9]?|100)$ && $mem =~ ^(0|[1-9][0-9]?|100)$ ]] || die '.env 阈值应为 0–100'
mkdir -p "$ROOT/out"
rc=0
alert() {
    log "告警：$*" | tee -a "$ROOT/out/alert.log" >&2
    rc=1
}
used=$(LC_ALL=C df -P "$ROOT" | awk 'NR==2{print $5}' | grep -oE '^[0-9]+')
ram=$(LC_ALL=C free -b | awk '/^Mem:/ && $2>0 {printf "%d",100*($2-$7)/$2}')
[[ $used =~ ^[0-9]+$ && $ram =~ ^[0-9]+$ ]] || die '无法读取磁盘或内存用量'
log "磁盘 $used%（阈值 $disk%），内存 $ram%（阈值 $mem%）"
if (( used > disk )); then alert "磁盘 $used% 超过 $disk%"; fi
if (( ram > mem )); then alert "内存 $ram% 超过 $mem%"; fi
for service in web db; do
    if ! id=$(dc ps -aq "$service") || [[ -z $id ]]; then
        alert "$service 未创建或 Docker 无法访问"
        continue
    fi
    if ! state=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "$id"); then
        alert "$service 状态读取失败"
    elif [[ $state != "running healthy" ]]; then
        alert "$service 状态 $state，预期 running healthy"
    else
        log "$service $state"
    fi
done
ss -Hltn "sport = :$WEB_PORT" || alert '无法查询监听端口'
host=$WEB_BIND
[[ $host == 0.0.0.0 ]] && host=127.0.0.1
if ! curl -fsS --max-time 3 "http://$host:$WEB_PORT/healthz" >/dev/null; then
    alert "Web 端口 $WEB_PORT 无法访问"
fi
if (( rc == 0 )); then log '巡检通过'; fi
exit "$rc"
