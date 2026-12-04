.PHONY: help build apptainer-build docker-build install conda-env \
        test-unit test test-container test-apptainer test-docker lint clean distclean

MSI_INSTALL_DIR  ?= $(CURDIR)/msi_install
APPTAINER        ?= apptainer
SIF_IMAGE        ?= $(CURDIR)/msi.sif
APPTAINER_TMPDIR ?= $(CURDIR)/.apptainer_tmp
DOCKER           ?= $(shell command -v docker 2>/dev/null || command -v podman 2>/dev/null || echo docker)
DOCKER_IMAGE     ?= msi:latest

ACTIVE_BASH_SCRIPTS := scripts/msi scripts/msi_cluster2reads scripts/msi_display_report scripts/msi_docker scripts/msi_fastq_stats.sh scripts/msi_install.sh scripts/msi_rename_columns.sh scripts/msi_shared.sh scripts/msi_tidyup_results scripts/msi_time_it tests/run_tests.sh tests/tests_aux.sh tests/run_unit_tests.sh

help:
	@echo "MSI Makefile targets (Apptainer is the default container runtime):"
	@echo "  make build            - Build container image (default: apptainer-build -> $(SIF_IMAGE))"
	@echo "  make apptainer-build  - Build Apptainer image ($(SIF_IMAGE)) from msi.def"
	@echo "  make docker-build     - Build Docker/Podman image ($(DOCKER_IMAGE)) from Dockerfile"
	@echo "  make install          - Install MSI and dependencies to MSI_INSTALL_DIR ($(MSI_INSTALL_DIR))"
	@echo "  make conda-env        - Create a conda environment with MSI dependencies"
	@echo "  make test-unit        - Run standalone unit tests (no bioinformatics tools required)"
	@echo "  make test             - Run full test suite locally (sources MSI_INSTALL_DIR/msi_env.sh if present)"
	@echo "  make test-container   - Run full test suite in container (default: test-apptainer)"
	@echo "  make test-apptainer   - Run full test suite inside $(SIF_IMAGE)"
	@echo "  make test-docker      - Run full test suite inside $(DOCKER_IMAGE)"
	@echo "  make lint             - Run bash -n, perl -cw, and shellcheck (if available)"
	@echo "  make clean            - Remove temporary test outputs (msi_tests_res)"
	@echo "  make distclean        - Remove temporary test outputs and $(SIF_IMAGE)"

build: apptainer-build

$(SIF_IMAGE): msi.def
	mkdir -p "$(APPTAINER_TMPDIR)"
	APPTAINER_TMPDIR="$(APPTAINER_TMPDIR)" $(APPTAINER) build --fakeroot "$@" msi.def
	rm -rf "$(APPTAINER_TMPDIR)"

apptainer-build: $(SIF_IMAGE)

docker-build:
	$(DOCKER) build -f Dockerfile -t "$(DOCKER_IMAGE)" .

install:
	./scripts/msi_install.sh -i "$(MSI_INSTALL_DIR)"

conda-env:
	./scripts/msi_install.sh -E

test-unit:
	./tests/run_unit_tests.sh

test:
	@if [ -f "$(MSI_INSTALL_DIR)/msi_env.sh" ]; then \
		bash -c 'source "$(MSI_INSTALL_DIR)/msi_env.sh" && ./tests/run_tests.sh'; \
	else \
		./tests/run_tests.sh; \
	fi

test-container: test-apptainer

test-apptainer: $(SIF_IMAGE)
	$(APPTAINER) exec --bind "$(CURDIR):/opt/msi" --pwd /opt/msi "$(SIF_IMAGE)" \
		bash -c 'source /opt/msi_install/msi_env.sh && ./tests/run_tests.sh'

test-docker:
	$(DOCKER) run --rm -v "$(CURDIR):/opt/msi" -w /opt/msi "$(DOCKER_IMAGE)" \
		bash -c 'source /opt/msi_install/msi_env.sh && ./tests/run_tests.sh'

lint:
	@echo "=== Checking bash syntax ==="
	@for f in $(ACTIVE_BASH_SCRIPTS); do \
		echo "bash -n $$f"; \
		bash -n "$$f" || exit 1; \
	done
	@echo "=== Checking perl syntax ==="
	perl -cw scripts/msi_clustr2map.pl
	perl -cw scripts/msi_clustr_add_size.pl
	@if command -v shellcheck >/dev/null 2>&1; then \
		echo "=== Running shellcheck (errors) ==="; \
		shellcheck -S error $(ACTIVE_BASH_SCRIPTS); \
	else \
		echo "shellcheck not installed, skipping."; \
	fi

clean:
	rm -rf msi_tests_res "$(APPTAINER_TMPDIR)"

distclean: clean
	rm -f "$(SIF_IMAGE)"
