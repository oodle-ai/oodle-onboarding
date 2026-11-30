PYTHON ?= 3.12
UV ?= uv
VENV := .venv
RUN := $(VENV)/bin/python

.PHONY: help setup up demo error test
help:
	@echo 'make setup         Install dependencies'
	@echo 'make tools-deploy  Create the Firestore and Parameter Manager tool resources'
	@echo 'make tools-check   Call the real tools without a model and export a diagnostic trace'
	@echo 'make demo          Run an ADK agent on Gemini and export its trace to Oodle'
	@echo 'make error         Run the agent during a real order-database outage'
	@echo 'make test          Verify the agent, tools, and OTLP export without Google Cloud or Oodle'
	@echo 'make orders-service Run the orders service alone (set ORDERS_SERVICE_URL to use it)'
	@echo 'make tools-snapshot Refresh the orders snapshot used during an outage'
	@echo 'make tools-destroy Remove the tool resources'

setup:
	$(UV) venv --python $(PYTHON) $(VENV)
	$(UV) pip install --python $(RUN) -r requirements.txt

up: demo

demo:
	$(RUN) app/main.py

# A real outage: the orders service's database client dials an address that never
# answers, so its Firestore call times out and the service returns 503. The agent
# falls back to the snapshot and escalates to a person.
error:
	ORDERS_OUTAGE=unreachable $(RUN) app/main.py --prompt 'Where is order ORD-1001, and can I still return it?'

test:
	$(RUN) verify_local.py
	CAPTURE_CONTENT=false $(RUN) verify_local.py
	$(RUN) verify_tools.py

.PHONY: orders-service tools-snapshot tools-deploy tools-status tools-destroy tools-check
orders-service:
	$(RUN) app/orders_service.py
tools-snapshot:
	$(RUN) manage_tools.py snapshot
tools-deploy:
	$(RUN) manage_tools.py deploy
tools-status:
	$(RUN) manage_tools.py status
tools-destroy:
	$(RUN) manage_tools.py destroy
tools-check:
	$(RUN) app/check_tools.py
