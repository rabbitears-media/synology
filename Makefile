# CI runs these same targets.
.DEFAULT_GOAL := help
.PHONY: help deps build lint style test test-unit test-spk test-dsm feed clean

# DSM's names for the CPU families packaged.
ARCHS ?= x86_64 armv8
BUILD_DIR ?= build
DIST := $(BUILD_DIR)/dist
export BUILD_DIR

help: ## Print this target list
	@grep -hE '^[a-z0-9-]+:.*##' $(MAKEFILE_LIST) \
		| sort -t: -k1,1 \
		| awk 'BEGIN {FS = ":.*## "}; {printf "  %-12s %s\n", $$1, $$2}'

deps: ## Check that the tools the build and tests need are installed
	scripts/deps.sh

# SERVER_VERSION is the server release to package; the newest by default.
build: ## Package the server release SERVER_VERSION for every arch in ARCHS into BUILD_DIR/dist
	@v="$${SERVER_VERSION:-$$(scripts/server-version.sh)}" && \
	for a in $(ARCHS); do \
		rm -f "$(DIST)"/rabbit-ears-*-"$$a".spk && scripts/build-spk.sh "$$v" "$$a" "$(DIST)" || exit $$?; \
	done

lint: ## shellcheck every script
	shellcheck --shell=sh spk/scripts/* test/dsm-sim.sh
	shellcheck scripts/*.sh

style: lint ## The scripts' style is shellcheck's

test-unit: ## Tests of the release tooling and the changelog's limits
	scripts/release-notes-test.sh
	scripts/changelog-test.sh
	scripts/feed-test.sh

test-spk: ## Check the structure of every package in BUILD_DIR/dist
	scripts/test-spk.sh "$(DIST)"/*.spk

test-dsm: ## Install, run, upgrade and remove every package in BUILD_DIR/dist in a DSM-like container
	@for spk in "$(DIST)"/*.spk; do scripts/test-dsm.sh "$$spk" || exit $$?; done

test: lint test-unit build test-spk test-dsm ## Every gate CI enforces

feed: ## Write the Package Center source for TAG, from the packages in BUILD_DIR/dist, into BUILD_DIR/site
	@test -n "$(TAG)" || { echo "usage: make feed TAG=v<version>" >&2; exit 1; }
	scripts/feed.sh "$(TAG)" "$(DIST)" "$(BUILD_DIR)/site"

clean: ## Remove build products and the download cache
	rm -rf "$(BUILD_DIR)"
