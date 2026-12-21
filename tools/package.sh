#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/../lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./tools/package.sh --out DIR'; }
if [[ ${1-} == --help ]]; then usage; exit 0; fi
[[ $# == 2 && $1 == --out && -n $2 ]] || bad_args
mkdir -p -- "$2"
dest=$(realpath -- "$2")
cd "$ROOT"
[[ -z $(git status --porcelain) ]] || die '打包前请提交源代码'
arch=$(docker image inspect -f '{{.Os}}-{{.Architecture}}' logops-web:qf52-ff2738342399)
[[ $arch == linux-amd64 ]] || die "当前镜像架构为 $arch，请按对应架构重新打包"
work=$(mktemp -d "$dest/.package.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
docker save logops-web:qf52-ff2738342399 logops-postgres:qf52-a3c40a6a77a9 logops-nginx:qf52-62d1c420c34a | gzip -1 > "$work/logops-images-$arch.tar.gz"
git bundle create "$work/logops.bundle" --all
git archive --format=zip -o "$work/logops-source.zip" HEAD
(
    cd -- "$work"
    sha256sum logops*.gz logops.bundle logops-source.zip > SHA256SUMS
)
mv -f -- "$work/"* "$dest/"
log "离线交付已打包到 $dest"
