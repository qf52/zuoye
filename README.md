# LogOps 课程网站日志分析

LogOps 从本地 Nginx access log 生成 Markdown 和 CSV，再由 Docker Compose 启动 Nginx 看板与 PostgreSQL 历史库。样例为脚本生成的 100,000 行数据，独立 IP 指去重后的来源地址数量。

## 三条部署命令

先在普通账号的 Bash 中执行准备步骤。需本机 Linux x86_64、Git、已授权的 Docker 和支持 --wait-timeout 的 Compose。使用老师分配的空闲端口，以下示例是 18081。请先确认老师允许演示电脑访问此端口。看板没有登录，仅用样例。

~~~bash
cd ~
git clone https://github.com/qf52/zuoye.git logops-prep
bash ~/logops-prep/offline/load.sh
~~~

准备成功后，从家目录开始演示。目标目录 x 和项目 demo1 必须未占用。

~~~bash
git clone ~/logops-prep ~/x
cd ~/x && ./init.sh && sed -i 's/^COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=demo1/;s/^WEB_BIND=.*/WEB_BIND=0.0.0.0/;s/^WEB_PORT=.*/WEB_PORT=18081/' .env
./deploy.sh --offline
~~~

docker compose port web 8080 应显示 0.0.0.0:18081。服务器自测用 http://127.0.0.1:18081/ ，电脑浏览器用 http://服务器可达地址:18081/ 。没有入站许可时请老师提供转发方式。不要公开数据库。

## 手工分析和现场验收（在以上部署之后执行）

~~~bash
./init.sh
./init.sh
./tools/sample.sh
./analyze.sh --log data/logs/access.log --top 10 --out out
head -n 12 out/report.md
head -n 10 out/summary.csv
docker compose config -q
./deploy.sh --offline
docker compose ps
curl -fsS http://127.0.0.1:18081/healthz
docker compose exec -T web whoami
docker compose stop web
./check.sh
echo "$?"
tail -n 5 out/alert.log
docker compose up -d --no-build --pull never --wait
docker inspect --format '{{json .Mounts}}' "$(docker compose ps -q web)"
~~~

不要将带展开密码的 compose config 全量输出给观众。故障演示后要恢复 Web。验收脚本会停止演示项目的 Web 一次，并重新启动，建议在专用环境运行。

## 指标口径

支持标准 Nginx combined access log。只统计合法请求行，统计路径时去掉查询参数，以日志的本地小时字段分桶，共 24 桶。状态码按 100–599 统计，5xx 按状态码和路径聚合，另给总数。畸形行计入 skipped。TOP N 相同请求数时按路径排序。输入为空时输出 0 和 24 个零值。真实日志可以替换 .env 的 LOG_PATH，或用 analyze.sh --log 指定路径。

## 镜像、巡检、计划任务

~~~bash
docker image load -i logops-images-linux-amd64.tar.gz
./deploy.sh                  # 包含 build，预拉取基础镜像；联网环境构建
./deploy.sh --offline        # 直接使用已载入的最终镜像
./check.sh                   # 默认磁盘超过 80% 或内存超过 90% 告警
./maintain.sh --daily        # 自行运行一次日报与归档
./maintain.sh --install-cron # 每 5 分钟巡检，每天 02:15 日报
./maintain.sh --remove-cron  # 仅移除本项目的任务块
make build
make up
make check
make report
~~~

cron 使用当前用户权限。以 root 安装时，项目应由 root 管理并放在 /opt 下。用 systemctl status cron 检查服务，用 crontab -l 查看计划。输出位置为 out/cron.log，告警在 out/alert.log。每日处理 data/logs/access-YYYY-MM-DD.log（昨天），如果没有则读取 LOG_PATH 指定的日志。报告按日归档在 out/archive，容器日志在 out/container-logs。归档按日保留 7 天。Docker 在线日志另受每服务 10 MB × 3 个滚动文件限制，超出后历史归档可能只有剩余部分。源日志由生产方轮转。out 中只有报告与 CSV 允许通过 Web 访问。

~~~bash
./tools/db.sh backup --file backups/logops.dump
./tools/db.sh restore --file backups/logops.dump --db logops_drill
./tools/db.sh verify
./tools/db.sh verify --db logops_drill
~~~

备份是 PostgreSQL 数据库的自定义格式全量逻辑备份。恢复写入新库，库名冲突会报错。比对记录数、日期数、总请求数和摘要。数据库使用命名卷 dbdata；docker compose down 保留它，down -v 会删除它。首次生成的 .env 权限为 600，随机密码本地生成。已有库的密码与 .env 必须一致，不能只改 .env 来轮换密码。

构建失败发生在更新服务之前。服务更新后的错误会触发回滚，首次失败移除本项目新建容器，已有部署尽力恢复原 Web 镜像以及原来的容器运行或停止状态，已有卷与已发布报告保留。恢复旧配置需要把 .env 和 conf 一并恢复到原版本。通过 --offline 可避开现场构建网络依赖。

## 六人分工

| 姓名 | 学号 | 角色 | 负责模块 |
| --- | --- | --- | --- |
| 待填 | 待填 | 1 组长与架构 | 数据流、目录、Git、展示开场 |
| 待填 | 待填 | 2 初始化与部署 | init.sh、deploy.sh、回滚 |
| 待填 | 待填 | 3 数据分析 | analyze.sh、样例、手工核对 |
| 待填 | 待填 | 4 容器与看板 | Dockerfile、Compose、健康、看板 |
| 待填 | 待填 | 5 巡检与计划任务 | check.sh、维护、日志归档 |
| 待填 | 待填 | 6 验收与迁移 | 卷、备份恢复、镜像包、文档 |
