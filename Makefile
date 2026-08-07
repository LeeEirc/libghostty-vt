SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

TARGETS := $(shell awk 'NF && substr($$1, 1, 1) != sprintf("%c", 35) { print $$1 }' config/targets.tsv)

.PHONY: help print-config list-targets bootstrap fetch build build-all package package-all test test-full checksums release-assets clean

help: ## Show available targets
	@awk 'BEGIN { FS = ":.*##"; printf "Usage: make <target>\n\n" } /^[a-zA-Z0-9_-]+:.*##/ { printf "  %-18s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

print-config: ## Print the effective versions and release tag
	@bash -c 'source scripts/lib/common.sh; printf "ZIG_VERSION=%s\nGHOSTTY_COMMIT=%s\nRELEASE_TAG=%s\n" "$$ZIG_VERSION" "$$GHOSTTY_COMMIT" "$$(release_tag)"'

list-targets: ## List supported package targets
	@source scripts/lib/common.sh; list_targets

bootstrap: ## Download and verify the configured Zig toolchain
	@./scripts/bootstrap.sh >/dev/null

fetch: ## Fetch and verify the configured Ghostty commit
	@./scripts/fetch-ghostty.sh >/dev/null

build: ## Build one target: make build TARGET=linux-amd64-glibc
	@test -n "$(TARGET)" || { echo 'TARGET is required' >&2; exit 2; }
	@./scripts/build.sh "$(TARGET)"

build-all: ## Cross-compile all configured targets
	@set -e; for target in $(TARGETS); do ./scripts/build.sh "$$target"; done

package: ## Package one target: make package TARGET=linux-amd64-glibc
	@test -n "$(TARGET)" || { echo 'TARGET is required' >&2; exit 2; }
	@./scripts/package.sh "$(TARGET)"

package-all: ## Package all configured targets
	@set -e; for target in $(TARGETS); do ./scripts/package.sh "$$target"; done

test: ## Check one packaged target: make test TARGET=linux-amd64-glibc
	@test -n "$(TARGET)" || { echo 'TARGET is required' >&2; exit 2; }
	@./scripts/test-package.sh "$(TARGET)"

test-full: test ## Run the selected Linux package in its baseline Docker image
	@./scripts/test-container.sh "$(TARGET)"

checksums: ## Generate SHA256SUMS for all release archives
	@./scripts/checksums.sh

release-assets: package-all checksums ## Build all release archives and checksums

clean: ## Remove generated build and dist directories (preserves caches)
	@rm -rf -- "$(CURDIR)/build" "$(CURDIR)/dist"
