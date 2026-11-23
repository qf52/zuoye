#!/usr/bin/env bash
set -Eeuo pipefail
# shellcheck source=lib/common.sh
source "$(dirname -- "$0")/../lib/common.sh"
usage(){ echo '用法：./tools/sample.sh [--help]'; }
case ${1-} in --help) usage; exit 0;; '') [[ $# -eq 0 ]] || bad_args;; *) bad_args;; esac
trap 'on_error "$LINENO" "$?"' ERR
mkdir -p "$ROOT/data/logs"
dest=$ROOT/data/logs/access.log
if [[ -f $dest ]]; then log '样例文件已存在，跳过'; exit 0; fi
tmp=$(mktemp "$ROOT/data/logs/.sample.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
LC_ALL=C awk 'BEGIN {
    for (i=0;i<100000;i++) {
        day=1+int(i/25000); hour=(i%5==0)?20:i%24;
        status=(i%100==0)?503:((i%100==1)?500:((i%10==2)?404:200));
        url=(i%4==0)?"/index.html":sprintf("/course/%02d",i%20);
        printf "10.20.%d.%d - - [%02d/Nov/2026:%02d:%02d:00 +0800] \"GET %s HTTP/1.1\" %d 512 \"-\" \"LogOpsFixture\"\n",
            int((i%1000)/250),1+i%250,day,hour,i%60,url,status;
    }
}' > "$tmp"
chmod 644 "$tmp"
if ln "$tmp" "$dest" 2>/dev/null; then log '已生成 100000 行样例日志'; elif [[ -f $dest ]]; then log '样例文件已存在，跳过'; else die '写入样例失败'; fi
