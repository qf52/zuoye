#!/bin/sh
set -eu
case "${WEB_INTERNAL_PORT:-}" in ''|*[!0-9]*) echo 'WEB_INTERNAL_PORT must be numeric' >&2; exit 2;; esac
if [ "$WEB_INTERNAL_PORT" -lt 1024 ] || [ "$WEB_INTERNAL_PORT" -gt 65535 ]; then
    echo 'WEB_INTERNAL_PORT must be 1024–65535' >&2
    exit 2
fi
src=/etc/logops/default.conf.template
if [ -r /etc/logops/conf/nginx.conf.template ]; then src=/etc/logops/conf/nginx.conf.template; fi
sed "s/@WEB_PORT@/$WEB_INTERNAL_PORT/g" "$src" > /tmp/logops-nginx.conf
exec nginx -c /tmp/logops-nginx.conf -g 'daemon off;'
