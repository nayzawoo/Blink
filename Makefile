.DEFAULT_GOAL := help

.PHONY: help install dev build check clean auth-hash secrets-encrypt vapid-keys \
        web-install web-dev web-build web-lint web-format web-typecheck web-pwa-assets \
        monitor-check monitor-build monitor-build-chat monitor-build-set monitor-test monitor-fmt monitor-lint \
        monitor-run-chat monitor-run-set setup-env \
        restart-service restart-chat restart-set \
        pm2-start pm2-reload pm2-stop pm2-status pm2-logs pm2-save

help: ## Show available shortcuts
	@awk 'BEGIN { FS = ":.*## "; printf "\nUsage: make <target>\n\n" } /^[a-zA-Z0-9_-]+:.*## / { printf "  \033[36m%-24s\033[0m %s\n", $$1, $$2 } END { printf "\n" }' $(MAKEFILE_LIST)

## Web

install: web-install ## Install web dependencies

web-install:
	cd web && npm install

dev: web-dev ## Start the Vite dev server at http://localhost:5173

web-dev:
	cd web && npm run dev

web-build: ## Build the production PWA
	cd web && npm run build

web-lint: ## Lint the web app
	cd web && npm run lint

web-typecheck: ## Typecheck the web app
	cd web && npm run typecheck

web-format: ## Format web sources
	cd web && npm run format

pwa-assets: web-pwa-assets ## Regenerate PWA icons from web/public/logo.svg

web-pwa-assets:
	cd web && npm run generate-pwa-assets

## Rust monitor

monitor-check: ## Check the Rust workspace
	cd blink-monitor && cargo check --workspace --all-targets

monitor-build: ## Build release binaries (both chat-agent & set-agent)
	cd blink-monitor && cargo build --release --workspace

monitor-build-chat: ## Build chat-agent only (-j 1, low-RAM safe for chatserver)
	cd blink-monitor && cargo build --release -p chat-agent -j 1

monitor-build-set: ## Build set-agent only (for setserver)
	cd blink-monitor && cargo build --release -p set-agent

monitor-test: ## Run Rust tests
	cd blink-monitor && cargo test --workspace

monitor-fmt: ## Format Rust sources
	cd blink-monitor && cargo fmt --all

monitor-lint: ## Clippy with warnings denied
	cd blink-monitor && cargo clippy --all-targets --all-features -- -D warnings

monitor-run-chat: ## Run chat-agent with blink-monitor/.env
	cd blink-monitor && cargo run -p chat-agent

monitor-run-set: ## Run set-agent with blink-monitor/.env
	cd blink-monitor && cargo run -p set-agent

setup-env: ## Create blink-monitor/.env from the chat example
	@test -f blink-monitor/.env || cp blink-monitor/.env.chat.example blink-monitor/.env
	@echo "Edit blink-monitor/.env before starting an agent."

auth-hash: ## Print a new PBKDF2 credential block for web/src/lib/auth-credentials.ts
	@node scripts/generate-auth-hash.mjs

secrets-encrypt: ## Print an AES-256-GCM encrypted secrets block for web/src/lib/encrypted-secrets.ts
	@node scripts/generate-encrypted-secrets.mjs

vapid-keys: ## Generate a new VAPID P-256 keypair for Web Push alerts
	@node scripts/generate-vapid-keys.mjs

## Production

pm2-start: web-build ## Build the PWA and start or reload it under PM2 on 127.0.0.1:8787
	pm2 startOrReload ecosystem.config.cjs --update-env

pm2-reload: web-build ## Rebuild and reload the PM2 web process
	pm2 reload blink-web --update-env

pm2-stop: ## Remove the PM2 web process
	-pm2 delete blink-web

pm2-status: ## Show PM2 process status
	pm2 status

pm2-logs: ## Tail the PM2 web logs
	pm2 logs blink-web

pm2-save: ## Persist the current PM2 process list
	pm2 save

restart-chat: ## Restart chat-agent systemd service (chatserver)
	@if [ "$$(id -u)" -eq 0 ]; then systemctl restart chat-agent; else sudo systemctl restart chat-agent; fi
	@systemctl is-active chat-agent

restart-set: ## Restart set-agent systemd service (setserver)
	@if [ "$$(id -u)" -eq 0 ]; then systemctl restart set-agent; else sudo systemctl restart set-agent; fi
	@systemctl is-active set-agent

restart-service: ## Restart active production services (chat-agent / set-agent / blink-web)
	@if systemctl list-unit-files chat-agent.service >/dev/null 2>&1 && systemctl is-enabled chat-agent >/dev/null 2>&1; then \
		echo "Restarting chat-agent..."; \
		if [ "$$(id -u)" -eq 0 ]; then systemctl restart chat-agent; else sudo systemctl restart chat-agent; fi; \
	fi
	@if systemctl list-unit-files set-agent.service >/dev/null 2>&1 && systemctl is-enabled set-agent >/dev/null 2>&1; then \
		echo "Restarting set-agent..."; \
		if [ "$$(id -u)" -eq 0 ]; then systemctl restart set-agent; else sudo systemctl restart set-agent; fi; \
	fi
	@if command -v pm2 >/dev/null 2>&1 && pm2 describe blink-web >/dev/null 2>&1; then \
		echo "Reloading blink-web (PM2)..."; \
		pm2 reload blink-web --update-env; \
	fi

## Aggregate

check: web-lint web-typecheck monitor-check ## Run all lint/typecheck/check tasks

build: web-build monitor-build ## Build web + monitor binaries

clean: ## Remove build output and installed dependencies
	rm -rf web/dist web/node_modules blink-monitor/target
