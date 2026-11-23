#!/usr/bin/env bash
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
die() { log "错误：$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "缺少依赖：$1"; }
bad_args() { printf '参数错误\n' >&2; usage >&2; exit 2; }
on_error() { log "失败：${0##*/} 第 $1 行，退出码 $2" >&2; }
load_env() {
    [[ -r $ROOT/.env ]] || die "先运行 ./init.sh"
    # .env 为本机可信配置，使用 KEY=VALUE。
    set -a
    # shellcheck source=/dev/null
    source "$ROOT/.env"
    set +a
}
dc() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env" -f "$ROOT/compose.yml" "$@"; }
