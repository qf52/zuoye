#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/../lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./tools/compare-image.sh [--help]（要求已缓存 nginx:latest，先部署 Web）'; }
case ${1-} in --help) usage; exit 0;; '') [[ $# -eq 0 ]] || bad_args;; *) bad_args;; esac
load_env
docker image inspect nginx:latest >/dev/null || die '请先拉取用于对照的 nginx:latest'
docker build --build-arg WEB_BASE=nginx:latest --build-arg "WEB_INTERNAL_PORT=$WEB_INTERNAL_PORT" \
    --tag logops-web:debian-baseline "$ROOT"
base=$(docker image inspect -f '{{.Size}}' logops-web:debian-baseline)
final=$(docker image inspect -f '{{.Size}}' logops-web:qf52-ff2738342399)
printf 'baseline_bytes=%s\nfinal_bytes=%s\n' "$base" "$final"
awk -v b="$base" -v f="$final" 'BEGIN {printf "reduction_percent=%.2f\n",100*(b-f)/b}'
