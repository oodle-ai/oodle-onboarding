PYTHON ?= 3.12
UV ?= uv
VENV := .venv
RUN := $(VENV)/bin/python

.PHONY: help setup up local demo error session test deploy invoke status destroy
help:
	@echo 'make setup    Install dependencies'
	@echo 'make local    Serve the AgentCore app locally on port 8080'
	@echo 'make demo     Call the local app (run make local in another terminal)'
	@echo 'make error    Send a tool-failure request to the local app'
	@echo 'make session  Send a three-turn session with a DynamoDB failure in turn 2'
	@echo 'make test     Verify the agent, runtime handler, and OTLP export offline'
	@echo 'make deploy   Deploy to AWS AgentCore Runtime'
	@echo 'make invoke   Call the deployed Runtime'
	@echo 'make status   Show deployment status'
	@echo 'make destroy  Remove the deployment using the toolkit confirmation prompt'

setup:
	$(UV) venv --python $(PYTHON) $(VENV)
	$(UV) pip install --python $(RUN) -r requirements.txt

up: local

local:
	$(RUN) app/main.py

demo:
	curl --fail-with-body -sS http://localhost:8080/invocations \
		-H 'Content-Type: application/json' \
		-d '{"prompt":"Where is order ORD-1001, and can I return it? Check the order and return policy. Also find AWS documentation on DynamoDB point-in-time recovery and include a source link."}'

error:
	curl --fail-with-body -sS http://localhost:8080/invocations \
		-H 'Content-Type: application/json' \
		-d '{"prompt":"Look up order ORD-ERROR. Do not retry if the lookup fails."}'

# Three turns of one AgentCore session. The second asks about a legacy order,
# whose lookup DynamoDB rejects (ValidationException), mid-conversation.
SESSION_ID ?= order-support-session-$(shell date +%s)-0000000000
INVOKE_LOCAL = curl --fail-with-body -sS http://localhost:8080/invocations \
	-H 'Content-Type: application/json' \
	-H 'X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: $(SESSION_ID)'
session:
	$(INVOKE_LOCAL) -d '{"prompt":"Where is my coffee grinder? The order is ORD-1002."}'; echo
	$(INVOKE_LOCAL) -d '{"prompt":"I also have an older order, ORD-0042, a desk fan from last year. Can you look it up? Do not retry if the lookup fails."}'; echo
	$(INVOKE_LOCAL) -d '{"prompt":"OK. Can I still return ORD-1001? Check the return policy, and find AWS documentation on DynamoDB point-in-time recovery with a source link."}'; echo

test:
	$(RUN) verify_local.py
	$(RUN) verify_tools.py

deploy:
	$(RUN) deploy.py

invoke:
	$(RUN) manage.py invoke '{"prompt":"Where is order ORD-1001, and can I return it? Check the order and return policy. Also find AWS documentation on DynamoDB point-in-time recovery and include a source link."}'

status:
	$(RUN) manage.py status

destroy:
	$(RUN) manage.py destroy

.PHONY: tools-deploy tools-status tools-destroy tools-check
tools-deploy:
	$(RUN) manage_tools.py deploy
tools-status:
	$(RUN) manage_tools.py status
tools-destroy:
	$(RUN) manage_tools.py destroy
tools-check:
	$(RUN) app/check_tools.py

.PHONY: invoke-tools
invoke-tools:
	$(RUN) manage.py invoke '{"mode":"tool-check"}'
