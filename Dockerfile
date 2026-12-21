ARG WEB_BASE=logops-nginx:qf52-62d1c420c34a
FROM ${WEB_BASE} AS site
WORKDIR /build
COPY web/index.html web/dashboard.js ./
RUN test -s index.html && test -s dashboard.js && chmod 644 index.html dashboard.js

FROM ${WEB_BASE}
ARG WEB_INTERNAL_PORT
ENV WEB_INTERNAL_PORT=${WEB_INTERNAL_PORT}
COPY --from=site /build/ /usr/share/nginx/html/
COPY web/start.sh /usr/local/bin/logops-start
RUN chmod 755 /usr/local/bin/logops-start
COPY web/nginx.conf.template /etc/logops/default.conf.template
USER nginx
EXPOSE ${WEB_INTERNAL_PORT}
HEALTHCHECK --interval=5s --timeout=3s --retries=5 CMD wget -q -O /dev/null "http://127.0.0.1:${WEB_INTERNAL_PORT}/healthz" || exit 1
ENTRYPOINT ["/usr/local/bin/logops-start"]
