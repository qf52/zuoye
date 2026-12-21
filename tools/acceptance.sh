#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/../lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./tools/acceptance.sh [--help]（在专用演示环境执行，会短暂停止并重启 Web）'; }
case ${1-} in --help) usage; exit 0;; '') [[ $# -eq 0 ]] || bad_args;; *) bad_args;; esac
cd "$ROOT"
tmp=$(mktemp -d)
web_stopped=0
cleanup(){
    if (( web_stopped )); then dc up -d --no-build --pull never web || log 'Web 自动恢复失败' >&2; fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
pass(){ log "通过 $*"; }
expect_code(){
    local expected=$1 got=0
    shift
    "$@" >"$tmp/output" 2>&1 || got=$?
    if (( got != expected )); then cat "$tmp/output" >&2; die "退出码 $got，预期 $expected"; fi
}
git log -1 --oneline
[[ -f README.md && -f Dockerfile && -f compose.yml && -f .env.example ]]
pass '01 仓库结构与 Git 历史'
./init.sh
first=$(sha256sum .env)
./init.sh | tee "$tmp/init"
grep -F '已存在，跳过' "$tmp/init"
[[ $first == "$(sha256sum .env)" ]]
pass '02 初始化幂等'
mkdir "$tmp/path"
for c in bash dirname date; do ln -s "$(command -v "$c")" "$tmp/path/$c"; done
expect_code 1 env PATH="$tmp/path" ./init.sh
grep -F '缺少依赖：docker' "$tmp/output"
pass '03 缺少 Docker 报错'
expect_code 2 ./analyze.sh --log
grep -F '用法' "$tmp/output"
./analyze.sh --help
pass '04 analyze 参数校验'
./tools/sample.sh
./analyze.sh --log data/logs/access.log --top 10 --out out
logfile=data/logs/access.log
total=$(wc -l <"$logfile")
ip=$(awk '{print $1}' "$logfile" | sort -u | wc -l)
errors=$(awk '$9>=500 && $9<600{n++}END{print n+0}' "$logfile")
printf '独立核对 total=%s IP=%s 5xx=%s\n' "$total" "$ip" "$errors"
grep -Fx "total,requests,$total" out/summary.csv
grep -Fx "unique,ip,$ip" out/summary.csv
grep -Fx "errors,5xx,$errors" out/summary.csv
pass '05 三项指标与原始日志一致'
for metric in total unique url status error hour; do grep -q "^$metric," out/summary.csv; done
grep -q '5xx明细' out/report.md
pass '06 报告包含六类指标'
load_env
start=$SECONDS
./deploy.sh --offline
elapsed=$((SECONDS-start))
(( elapsed < 600 )) || die '部署超时'
host=$WEB_BIND
[[ $host == 0.0.0.0 ]] && host=127.0.0.1
curl -fsS "http://$host:$WEB_PORT/healthz"
curl -fsS "http://$host:$WEB_PORT/" >"$tmp/index.html"
grep -q '课程网站访问看板' "$tmp/index.html"
curl -fsS "http://$host:$WEB_PORT/report/summary.csv" >"$tmp/web.csv"
cmp out/summary.csv "$tmp/web.csv"
size=$(docker image inspect -f '{{.Size}}' logops-web:qf52-ff2738342399)
printf 'web image bytes=%s\n' "$size"
(( size < 100000000 )) || die 'Web 镜像大于 100 MB'
pass '07 镜像与 HTTP 输出'
name=$(dc exec -T web whoami)
printf 'Web user=%s\n' "$name"
[[ $name != root ]]
pass '08 Web 非 root'
dc config -q
dc ps
for service in web db; do
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$(dc ps -q "$service")") == healthy ]]
done
pass '09 双服务 healthy'
files=$(sha256sum data/logs/access.log out/report.md out/summary.csv)
db_before=$(./tools/db.sh verify)
dc down
dc up --wait --wait-timeout "$HEALTH_TIMEOUT" --no-build --pull never
[[ $files == "$(sha256sum data/logs/access.log out/report.md out/summary.csv)" ]]
[[ $db_before == "$(./tools/db.sh verify)" ]]
docker inspect -f '{{range .Mounts}}{{println .Type .Destination "RW=" .RW}}{{end}}' "$(dc ps -q web)"
docker inspect -f '{{range .Mounts}}{{println .Type .Destination}}{{end}}' "$(dc ps -q db)"
pass '10 容器重建后文件与数据库完整'
dc stop web
web_stopped=1
expect_code 1 ./check.sh
cat "$tmp/output"
tail -n 4 out/alert.log
grep -q 'web 状态' "$tmp/output"
dc up --wait --wait-timeout "$HEALTH_TIMEOUT" --no-build --pull never
web_stopped=0
./check.sh
pass '11 故障巡检非零并写告警'
expect_code 1 ./check.sh --disk 0 --mem 0
grep -E '磁盘 .* 超过 0%|内存 .* 超过 0%' "$tmp/output"
grep -q '磁盘 .* 超过 0%' "$tmp/output"
grep -q '内存 .* 超过 0%' "$tmp/output"
pass '附加 磁盘和内存阈值均触发'
pass "12 一键部署 $elapsed 秒"
previous=$(docker inspect -f '{{.Image}}' "$(dc ps -q web)")
expect_code 1 ./deploy.sh --offline --log "$tmp/no-such.log"
grep -F '部署失败，开始回滚' "$tmp/output"
[[ $previous == "$(docker inspect -f '{{.Image}}' "$(dc ps -q web)")" ]]
[[ $files == "$(sha256sum data/logs/access.log out/report.md out/summary.csv)" ]]
./check.sh
pass '附加 回滚后旧镜像与报告仍可用'
dump="$tmp/logops.dump"
restore=logops_drill_$$
./tools/db.sh backup --file "$dump"
./tools/db.sh restore --file "$dump" --db "$restore"
./tools/db.sh verify
[[ $(./tools/db.sh verify) == "$(./tools/db.sh verify --db "$restore")" ]]
./tools/db.sh verify --db "$restore"
dc exec -T db dropdb -U "$POSTGRES_USER" "$restore"
pass '附加 数据库全量备份恢复及摘要一致'
p=$(date -d '8 days ago' +%F)
mkdir -p "out/archive/$p" "out/container-logs/$p"
touch "out/archive/$p/quiz-fixture" "out/container-logs/$p/quiz-fixture"
./maintain.sh --daily
[[ ! -d out/archive/$p && ! -d out/container-logs/$p ]]
[[ -s out/archive/$(date +%F)/report.md && -f out/container-logs/$(date -d yesterday +%F)/web.log ]]
pass '附加 日报与容器日志七天归档'
make report
make check
pass '附加 Makefile report/check'
