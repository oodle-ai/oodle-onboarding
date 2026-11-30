.PHONY: help build up down logs logs-app logs-collector verify \
	test-enrich test-guardrail test-leads test-all clean

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "}; \
			{printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

build: ## Build containers
	docker compose build

up: ## Start all services
	docker compose up --build -d

down: ## Stop all services
	docker compose down

logs: ## Tail all logs
	docker compose logs -f

logs-app: ## Tail app logs
	docker compose logs -f app

logs-collector: ## Tail collector logs
	docker compose logs -f otel-collector

verify: ## Check the app and its spans offline, no API key needed
	uv run --no-project --python 3.12 \
		--with-requirements app/requirements.txt app/verify_local.py

test-enrich: ## Three question types about one company, one call
	@curl -s -X POST http://localhost:8103/enrich \
		-H 'Content-Type: application/json' \
		-d '{"company": "Vercel", "website": "https://vercel.com"}' \
		| python3 -m json.tool

test-guardrail: ## A current claim, then a stale one
	@curl -s -X POST http://localhost:8103/guardrail \
		-H 'Content-Type: application/json' \
		-d '{"claim": "California SB 253 climate disclosure rules apply in 2026.", "action": "Email the compliance reminder to California customers."}' \
		| python3 -m json.tool
	@curl -s -X POST http://localhost:8103/guardrail \
		-H 'Content-Type: application/json' \
		-d '{"claim": "Google still sells Stadia subscriptions.", "action": "Recommend Stadia to the customer."}' \
		| python3 -m json.tool

test-leads: ## Route a batch of leads concurrently
	@curl -s -X POST http://localhost:8103/route-leads \
		-H 'Content-Type: application/json' \
		-d '{}' \
		| python3 -m json.tool

test-all: ## Run all test requests
	@echo "=== Enrich ===" && $(MAKE) test-enrich
	@echo "\n=== Guardrail ===" && $(MAKE) test-guardrail
	@echo "\n=== Leads ===" && $(MAKE) test-leads

clean: ## Stop services and remove volumes
	docker compose down -v --remove-orphans
