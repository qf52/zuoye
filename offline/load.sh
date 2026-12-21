#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
fail(){ echo "停止：$*" >&2; exit 1; }
[[ $(uname -sm) == "Linux x86_64" ]] || fail "需要 Linux x86_64"
for x in docker git awk sed grep sort cut uniq head tail wc tr date od sha256sum flock curl ss free df realpath mktemp ln dirname install; do
 command -v "$x" >/dev/null || fail "缺少 $x，请联系老师"
done
[[ -z ${DOCKER_HOST:-} || $DOCKER_HOST == unix://* ]] || fail "仅使用本机 Docker"
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]] || fail "需要本机 Docker 上下文"
docker info >/dev/null || fail "请老师确认本账号有 Docker 使用权限"
docker compose up --help | grep -- --wait-timeout >/dev/null || fail "需支持 --wait-timeout 的 Compose"
[[ -z ${COMPOSE_PROJECT_NAME:-}${COMPOSE_FILE:-}${WEB_PORT:-}${WEB_BIND:-}${WEB_INTERNAL_PORT:-} ]] || fail "当前终端有配置覆盖变量，请换干净终端"
[[ ! -e ~/x ]] || fail "~/x 已存在，请勿覆盖"
[[ -z $(ss -Hltn 'sport = :18081') && -z $(docker ps -q --filter publish=18081) ]] || fail "18081 已占用"
filter=label=com.docker.compose.project=demo1
[[ -z $(docker ps -aq --filter "$filter") && -z $(docker volume ls -q --filter "$filter") && -z $(docker network ls -q --filter "$filter") && -z $(docker volume ls -q --filter name=^demo1_dbdata$) ]] || fail "demo1 已在使用"
sha256sum -c SHA256SUMS
missing=0
conflict=0
while read -r tag id index; do
 current=$(docker image inspect --format '{{.Id}}' "$tag" 2>/dev/null || true)
 if [[ -z $current ]]; then
  if [[ $tag != nginx:alpine ]]; then missing=1; fi
 elif [[ $current != "$id" && $current != "$index" ]]; then
  [[ $tag == nginx:alpine ]] || fail "同名镜像版本不同 $tag，请老师提供独立环境"
  conflict=1
 fi
done < image-ids.txt
if ((missing)); then
 (( ! conflict )) || fail "nginx:alpine 标签冲突，停止导入以免覆盖"
 cat images.00 images.01 images.02 images.03 | docker load
fi
while read -r tag id index; do
 [[ $tag == nginx:alpine ]] && continue
 current=$(docker image inspect --format '{{.Id}}' "$tag")
 [[ $current == "$id" || $current == "$index" ]] || fail "校验失败 $tag"
done < image-ids.txt
echo '准备完成。回到家目录，从 git clone ~/logops-prep ~/x 开始。'
