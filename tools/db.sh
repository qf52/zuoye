#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/../lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage(){ echo '用法：./tools/db.sh sync --file CSV | backup --file DUMP | restore --file DUMP --db NEW_DB | verify --db DB'; }
op=${1-}
case $op in --help) usage; exit 0;; sync|backup|restore|verify) shift;; *) bad_args;; esac
file=''
db=''
while (( $# )); do
    [[ $# -ge 2 && -n $2 && $2 != --* ]] || bad_args
    case $1 in --file) file=$2;; --db) db=$2;; *) bad_args;; esac
    shift 2
done
[[ -z $db || $db =~ ^[a-z][a-z0-9_]{0,47}$ ]] || bad_args
case $op in
    sync|backup) [[ -n $file && -z $db ]] || bad_args;;
    restore) [[ -n $file && -n $db ]] || bad_args;;
    verify) [[ -z $file ]] || bad_args;;
esac
load_env
case $op in
    sync)
        [[ -r $file ]] || die "无法读取 $file"
        {
            printf '%s\n' 'BEGIN;' \
                'CREATE TABLE IF NOT EXISTS report_metrics (report_day date NOT NULL, metric text NOT NULL, key text NOT NULL, value bigint NOT NULL, PRIMARY KEY (report_day,metric,key));' \
                'CREATE TEMP TABLE draft (metric text,key text,value bigint);' \
                '\copy draft FROM STDIN WITH (FORMAT csv, HEADER true)'
            cat -- "$file"
            printf '%s\n' '\.' 'DELETE FROM report_metrics WHERE report_day=CURRENT_DATE;' \
                'INSERT INTO report_metrics SELECT CURRENT_DATE,metric,key,value FROM draft;' 'COMMIT;'
        } | dc exec -T db psql -Xq -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"
        log '统计结果已写入 PostgreSQL';;
    backup)
        umask 077
        mkdir -p -- "$(dirname -- "$file")"
        temp=$(mktemp "$(dirname -- "$file")/.dump.XXXXXX")
        trap 'rm -f -- "$temp"' EXIT
        dc exec -T db pg_dump -Fc -U "$POSTGRES_USER" "$POSTGRES_DB" > "$temp"
        [[ -s $temp ]] || die '备份为空'
        mv -f -- "$temp" "$file"
        log "数据库全量备份：$file";;
    restore)
        [[ $db != "$POSTGRES_DB" && -s $file ]] || die '请提供有效备份和新库名'
        dc exec -T db createdb -U "$POSTGRES_USER" "$db"
        if ! dc exec -T db pg_restore --exit-on-error --single-transaction -U "$POSTGRES_USER" -d "$db" < "$file"; then
            dc exec -T db dropdb -U "$POSTGRES_USER" "$db" || log "清理失败，请检查 $db" >&2
            die '恢复失败'
        fi
        log "已恢复到新库 $db";;
    verify)
        dc exec -T db psql -X -U "$POSTGRES_USER" -d "${db:-$POSTGRES_DB}" -v ON_ERROR_STOP=1 -c \
          "SELECT count(*) AS rows, count(DISTINCT report_day) AS days, sum(value) FILTER (WHERE metric='total') AS total_requests, md5(string_agg(m::text, E'\\n' ORDER BY report_day,metric,key)) AS digest FROM report_metrics AS m;";;
esac
