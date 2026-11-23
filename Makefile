.PHONY: build up check report
build:
	./init.sh
	docker compose build web
up:
	./deploy.sh
check:
	./check.sh
report:
	./tools/sample.sh
	./analyze.sh --log data/logs/access.log --top 10 --out out
