#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/lib/common.sh"
trap 'on_error "$LINENO" "$?"' ERR
usage() { echo '用法：./analyze.sh --log FILE --top N --out DIR'; }
file=''
top=''
out=''
while (( $# )); do
    case $1 in
        --help) usage; exit 0;;
        --log|--top|--out)
            [[ $# -ge 2 && -n $2 && $2 != --* ]] || bad_args
            case $1 in --log) file=$2;; --top) top=$2;; --out) out=$2;; esac
            shift 2;;
        *) bad_args;;
    esac
done
[[ -n $file && -n $out && $top =~ ^[1-9][0-9]{0,2}$ ]] || bad_args
[[ -f $file && -r $file ]] || die "读取失败：$file"
export LC_ALL=C
mkdir -p -- "$out"
work=$(mktemp -d "$out/.report.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
awk -v invalid="$work/invalid" '
    BEGIN { OFS="\t" }
    {
        if ($4 !~ /^\[[0-9][0-9]\/[A-Za-z][A-Za-z][A-Za-z]\/[0-9][0-9][0-9][0-9]:[0-2][0-9]:/ ||
            $6 !~ /^"[A-Z]+$/ || $7 !~ /^\// || $8 !~ /^HTTP\/[^ ]+"$/ ||
            $9 !~ /^[1-5][0-9][0-9]$/ || substr($4,14,2)+0 > 23) { bad++; next }
        url=$7; sub(/\?.*/, "", url); gsub(/\|/, "%7C", url);
        print $1,url,$9,substr($4,14,2)
    }
    END { print bad+0 > invalid }
' "$file" > "$work/rows"
total=$(wc -l < "$work/rows")
ips=$(cut -f1 "$work/rows" | sort -u | wc -l)
bad=$(<"$work/invalid")
errors=$(grep -c $'\t5[0-9][0-9]\t' "$work/rows") || [[ $? -eq 1 ]]
cut -f2 "$work/rows" | sort | uniq -c | sort -k1,1nr -k2,2 | sed -n "1,${top}p" > "$work/urls"
cut -f3 "$work/rows" | sort | uniq -c > "$work/status"
awk -F '\t' '$3 >= 500 {k=$3 " " $2; seen[k]++} END {for(k in seen) print seen[k],k}' "$work/rows" |
    sort -k1,1nr -k2,2 -k3,3 > "$work/5xx"
awk -F '\t' '{n[$4]++} END{for(i=0;i<24;i++){h=sprintf("%02d",i);print n[h]+0,h}}' "$work/rows" > "$work/hour"
report=$work/report.md
csv=$work/summary.csv
printf '# 访问日志报告\n\n有效请求：%s  \n独立 IP：%s  \n跳过格式异常：%s  \n5xx 总次数：%s\n' "$total" "$ips" "$bad" "$errors" > "$report"
printf 'metric,key,value\ntotal,requests,%s\nunique,ip,%s\nskipped,invalid,%s\nerrors,5xx,%s\n' "$total" "$ips" "$bad" "$errors" > "$csv"
section() {
    local id=$1 title=$2 label=$3 source=$4 count key safe
    printf '\n## %s\n\n| %s | 请求数 |\n| --- | ---: |\n' "$title" "$label" >> "$report"
    while read -r count key; do
        printf '| %s | %s |\n' "$key" "$count" >> "$report"
        safe=${key//\"/\"\"}
        printf '%s,"%s",%s\n' "$id" "$safe" "$count" >> "$csv"
    done < "$source"
}
section url "TOP $top 页面" 页面 "$work/urls"
section status 状态码分布 状态码 "$work/status"
section error 5xx明细 '状态码与页面' "$work/5xx"
section hour 按小时统计 小时 "$work/hour"
chmod 644 "$report" "$csv"
exec 9>"$out/.publish.lock"
flock 9
mv -f -- "$report" "$out/report.md"
mv -f -- "$csv" "$out/summary.csv"
log "报告完成：$out（$total 条有效请求，$bad 条跳过）"
