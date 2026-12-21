#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./deploy.sh [--offline] [--log FILE]'; }
offline=0
input=
while (( $# )); do
    case $1 in
        --help) usage; exit 0;;
        --offline) offline=1; shift;;
        --log) [[ $# -ge 2 && -n $2 && $2 != --* ]] || bad_args; input=$(realpath -m -- "$2"); shift 2;;
        *) bad_args;;
    esac
done
"$ROOT/init.sh"
load_env
if [[ -z $input ]]; then
    input=$ROOT/$LOG_PATH
    if [[ $LOG_PATH == data/logs/access.log && ! -f $input ]]; then "$ROOT/tools/sample.sh"; fi
fi
dc config -q
exec 9>"$ROOT/out/.deploy.lock"
flock -n 9 || die '已有部署正在进行'
old_web=$(dc ps -aq web)
old_db=$(dc ps -aq db)
for cid in $old_web $old_db; do
    owner=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$cid")
    [[ $owner == "$ROOT" ]] || die "项目 $COMPOSE_PROJECT_NAME 已被其他目录使用，不会修改其容器"
done
published=$(docker ps --no-trunc --format '{{.ID}} {{.Ports}}' | awk -v p=":$WEB_PORT->" 'index($0,p){print $1}')
for cid in $published; do
    [[ -n $old_web && $cid == "$old_web"* ]] || die "端口 $WEB_PORT 已被其他容器使用，请联系老师，未停止其他服务"
done
if [[ -z $old_web && -n $(ss -Hltn "sport = :$WEB_PORT") ]]; then
    die "端口 $WEB_PORT 已被占用，请联系老师"
fi
old_web_image=
old_web_state=
old_db_state=
if [[ -n $old_web ]]; then
    old_web_image=$(docker inspect -f '{{.Image}}' "$old_web")
    old_web_state=$(docker inspect -f '{{.State.Status}}' "$old_web")
fi
if [[ -n $old_db ]]; then old_db_state=$(docker inspect -f '{{.State.Status}}' "$old_db"); fi
previous_tag=$(docker image inspect -f '{{.Id}}' logops-web:qf52-ff2738342399 2>/dev/null || true)
work=$(mktemp -d "$ROOT/out/.deploy.XXXXXX")
touched=0
cleanup() {
    local rc=$?
    trap - EXIT ERR
    rm -rf -- "$work"
    if (( rc != 0 && touched )); then
        log '部署失败，开始回滚'
        if [[ -z $old_web && -z $old_db ]]; then
            dc down || log '回滚未完成，请检查 Compose' >&2
        else
            if [[ -n $old_web_image ]]; then
                if ! docker tag "$old_web_image" logops-web:qf52-ff2738342399 || ! dc up -d --no-build --pull never web; then
                    log '原 Web 容器恢复失败，请检查 Compose' >&2
                fi
                if [[ $old_web_state != running ]]; then dc stop web || log '原 Web 停止状态未恢复' >&2; fi
            else
                dc rm -fs web || log '新 Web 容器清理失败' >&2
            fi
            if [[ -z $old_db ]]; then dc rm -fs db || log '新数据库容器清理失败' >&2
            elif [[ $old_db_state != running ]]; then dc stop db || log '原数据库停止状态未恢复' >&2; fi
        fi
        if [[ -n $previous_tag && -z $old_web_image ]]; then
            docker tag "$previous_tag" logops-web:qf52-ff2738342399 || log '原镜像标签恢复失败' >&2
        fi
    fi
    exit "$rc"
}
trap cleanup EXIT
docker image inspect logops-postgres:qf52-a3c40a6a77a9 >/dev/null 2>&1 || die '缺少 logops-postgres:qf52-a3c40a6a77a9。先运行 bash offline/load.sh'
if (( offline )); then
    docker image inspect logops-web:qf52-ff2738342399 >/dev/null 2>&1 || die '请先运行 bash offline/load.sh'
else
    docker image inspect logops-nginx:qf52-62d1c420c34a >/dev/null 2>&1 || die '缺少 logops-nginx:qf52-62d1c420c34a。先运行 bash offline/load.sh'
    log '构建 Web 镜像'
    dc build web
fi
touched=1
log '启动 Web 与数据库，等待健康检查'
dc up --wait --wait-timeout "$HEALTH_TIMEOUT" --no-build --pull never
"$ROOT/analyze.sh" --log "$input" --top 10 --out "$work"
"$ROOT/tools/db.sh" sync --file "$work/summary.csv"
exec 8>"$ROOT/out/.publish.lock"
flock 8
mv -f -- "$work/report.md" "$ROOT/out/report.md"
mv -f -- "$work/summary.csv" "$ROOT/out/summary.csv"
dc ps
host=$WEB_BIND
[[ $host == 0.0.0.0 ]] && host=127.0.0.1
log "部署完成 http://$host:$WEB_PORT/"
