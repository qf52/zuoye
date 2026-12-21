#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage() { echo '用法：./init.sh [--help]'; }
case ${1-} in --help) usage; exit 0;; '') [[ $# -eq 0 ]] || bad_args;; *) bad_args;; esac
for c in bash docker awk sed grep sort od flock curl ss free df; do need "$c"; done
docker compose version >/dev/null || die '需要 Docker Compose v2'
mkdir -p "$ROOT/data/logs" "$ROOT/out" "$ROOT/conf"
if [[ -e $ROOT/.env ]]; then
    log '.env 已存在，跳过'
else
    project=$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' "$ROOT/.env.example")
    if docker volume inspect "${project}_dbdata" >/dev/null 2>&1; then
        die "已有 ${project}_dbdata 卷，请确认原项目和配置，未生成新密码"
    fi
    umask 077
    temp=$(mktemp "$ROOT/.env.XXXXXX")
    trap 'rm -f -- "$temp"' EXIT
    secret=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
    sed "s/^POSTGRES_PASSWORD=GENERATE$/POSTGRES_PASSWORD=$secret/" "$ROOT/.env.example" > "$temp"
    if ln "$temp" "$ROOT/.env" 2>/dev/null; then
        log '.env 已生成，权限 600'
    elif [[ -f $ROOT/.env ]]; then
        log '.env 已存在，跳过'
    else
        die '无法发布 .env'
    fi
fi
log '初始化完成'
