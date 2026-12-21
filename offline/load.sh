#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
fail(){ echo "停止：$*" >&2; exit 1; }
[[ $(uname -sm) == "Linux x86_64" ]] || fail "需要 Linux x86_64"
for x in docker git awk sed grep sort cut uniq head tail wc tr date od sha256sum flock curl ss free df realpath mktemp ln dirname install tar gzip; do
 command -v "$x" >/dev/null || fail "缺少 $x，请联系老师"
done
[[ -z ${DOCKER_HOST:-} || $DOCKER_HOST == unix://* ]] || fail "仅使用本机 Docker"
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]] || fail "需要本机 Docker 上下文"
docker info >/dev/null || fail "请老师确认本账号有 Docker 使用权限"
docker compose up --help | grep -- --wait-timeout >/dev/null || fail "需支持 --wait-timeout 的 Compose"
unset COMPOSE_PROJECT_NAME COMPOSE_FILE WEB_PORT WEB_BIND WEB_INTERNAL_PORT
sha256sum -c SHA256SUMS
missing=0
while read -r tag id manifest; do
 current=$(docker image inspect --format '{{.Id}}' "$tag" 2>/dev/null || true)
 if [[ -z $current ]]; then
  missing=1
 elif [[ $current != "$id" && $current != "$manifest" ]]; then
  fail "课程专用标签 $tag 的内容不符，已保留原镜像"
 fi
done < image-ids.txt
if ((missing)); then
 # Only take content-addressed blobs from the original save archive.
 # Substitute project-specific names before Docker sees any image tags.
 tmp=$(mktemp -d)
 trap 'rm -rf -- "$tmp"' EXIT
 cat images.00 images.01 images.02 images.03 | tar -xzf - -C "$tmp" blobs
 tar -cf - manifest.json index.json oci-layout -C "$tmp" blobs | docker load
fi
while read -r tag id manifest; do
 current=$(docker image inspect --format '{{.Id}}' "$tag")
 [[ $current == "$id" || $current == "$manifest" ]] || fail "校验失败 $tag"
 echo "镜像已就绪 $tag"
done < image-ids.txt
echo '准备完成。留在当前项目目录，下一步执行 ./init.sh'
