# local-ai-lab — command interface. All logic lives in scripts/.
SHELL := /usr/bin/env bash
ENGINE ?= $(shell grep -E '^ENGINE=' .env 2>/dev/null | cut -d= -f2 || echo lamq)
ENGINE := $(or $(ENGINE),lamq)
S := scripts

.PHONY: help preflight setup doctor profile build start stop restart status logs gpu download eval \
        benchmark report smoke update rollback uninstall uninstall-full portless portless-remove

help: ## list targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

preflight: ## read-only host audit (WRITE=1 saves docs/preflight-report.md)
	@$(S)/preflight.sh $(if $(WRITE),--write)
setup: ## idempotent setup for ENGINE (asks before any host change or download)
	@$(S)/setup.sh $(ENGINE)
doctor: ## verify GPU/CDI/container/PyTorch plumbing
	@$(S)/doctor.sh
profile: ## apply config/profiles/P.env to .env (e.g. P=lamq-5.3-fast)
	@$(S)/profile.sh $(P)
build: ## build ENGINE image (FORCE_BUILD=1 to rebuild)
	@$(S)/build.sh $(ENGINE)

start: ## start ENGINE (refuses if GPU busy with the other engine)
	@$(S)/start.sh $(ENGINE)
stop: ## stop engines, release GPU (keeps volumes/config)
	@$(S)/stop.sh
restart: stop start ## stop + start ENGINE
status: ## containers, health, VRAM, volumes
	@$(S)/status.sh
logs: ## follow engine logs
	@source $(S)/lib.sh && load_env && compose --profile lamq --profile llamacpp logs -f --tail 100
gpu: ## nvidia-smi snapshot
	@nvidia-smi

download: ## download MODEL=<id from config/models.yaml>
	@test -n "$(MODEL)" || { echo "usage: make download MODEL=<id>"; grep -E '^  [a-z0-9.-]+:$$' config/models.yaml; exit 1; }
	@$(S)/download-model.sh $(MODEL)
smoke: ## API smoke tests against running engine
	@tests/smoke/smoke.sh
benchmark: ## benchmark running ENGINE (PROFILE=<label> SUITE=perf|quality|all)
	@$(S)/benchmark.sh $(ENGINE) $(or $(PROFILE),default) $(or $(SUITE),all)
eval: ## HumanEval+ pass@1 on running engine (PROFILE=<label>, LIMIT=N; CANONICAL=1 self-check)
	@if [ "$(CANONICAL)" = 1 ]; then scripts/eval-humaneval.sh --canonical; else LIMIT=$(LIMIT) scripts/eval-humaneval.sh $(or $(PROFILE),default); fi

report: ## build markdown report from benchmarks/results
	@$(S)/report.sh

update: ## show upstream versions; ENGINE=lamq REF=<sha> | ENGINE=llamacpp REF=<tag> to test+promote
	@$(S)/update.sh $(if $(REF),$(ENGINE) $(REF),check)
rollback: ## restore previous ENGINE image
	@$(S)/rollback.sh $(ENGINE)
uninstall: ## soft uninstall (keeps models/config/results)
	@$(S)/uninstall.sh soft
uninstall-full: ## remove project containers, images, volumes, .env (asks)
	@$(S)/uninstall.sh full

portless: ## opt-in: https://api.local-ai-lab.localhost -> API port
	@source $(S)/lib.sh && load_env && portless alias api.local-ai-lab "$${API_PORT:-18080}" && portless get api.local-ai-lab
portless-remove: ## remove the portless route
	@portless alias --remove api.local-ai-lab
