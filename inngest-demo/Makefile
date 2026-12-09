.PHONY: tunnel-url up down logs logs-prom logs-agent targets clean status help

help:
	@echo "Inngest Cloud demo (Prometheus scrape of Inngest to Oodle, APM through the Datadog Agent)"
	@echo ""
	@echo "  make up          - Build and start all services"
	@echo "  make down        - Stop all services"
	@echo "  make logs        - View app logs"
	@echo "  make logs-agent  - View Datadog Agent logs"
	@echo "  make logs-prom   - View Prometheus logs"
	@echo "  make targets    - Show the Inngest scrape target health"
	@echo "  make status      - Show running containers"
	@echo "  make clean       - Stop and remove volumes"

up:
	docker compose up --build -d

down:
	docker compose down

logs:
	docker compose logs -f app

logs-prom:
	docker compose logs -f prometheus

logs-agent:
	docker compose logs -f datadog-agent

targets:
	@echo 'Open http://localhost:9090/targets'; curl -s localhost:9090/api/v1/targets | python3 -c "import sys,json; [print(t['labels']['job'], t['health'], t['lastError']) for t in json.load(sys.stdin)['data']['activeTargets']]"

status:
	docker compose ps

clean:
	docker compose down -v

tunnel-url:
	@docker compose logs tunnel 2>&1 | grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' | tail -1
