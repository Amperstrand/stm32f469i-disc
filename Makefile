CHIP       ?= STM32F469NIHx
TARGET     := thumbv7em-none-eabihf
CARGO      ?= cargo

# The hardware suites are read from cargo by run_tests.sh (`./run_tests.sh --list`);
# the examples to build by scripts/build-examples.sh. No list lives here: the lists
# that did named examples that no longer existed, and `make check` failed on main.

# ============================================================
# Software-only checks (no hardware)
# ============================================================

.PHONY: check clippy doc fmt build-all

check: build-all clippy doc
	@echo "=== All software checks passed ==="

build-all:
	$(CARGO) build --release --target $(TARGET) --lib
	$(CARGO) build --release --target $(TARGET) --lib --no-default-features
	$(CARGO) build --release --target $(TARGET) --lib --features framebuffer
	./scripts/build-examples.sh

clippy:
	$(CARGO) clippy --release --target $(TARGET) -- -D warnings
	$(CARGO) clippy --release --target $(TARGET) --features framebuffer -- -D warnings
	./scripts/build-examples.sh clippy

doc:
	$(CARGO) doc --no-deps --target $(TARGET)
	$(CARGO) doc --no-deps --target $(TARGET) --features framebuffer,touch,defmt,rng

fmt:
	$(CARGO) fmt --all -- --check

fmt-fix:
	$(CARGO) fmt --all

# ============================================================
# Hardware tests (requires probe-rs + STM32F469I-DISCO)
# ============================================================

.PHONY: test probe-test usb-test

test: probe-test

probe-test:
	@echo "Running probe-rs test suite via run_tests.sh"
	./run_tests.sh all

usb-test:
	@echo "Running USB standalone test via scripts/usb_test.sh"
	./scripts/usb_test.sh

# ============================================================
# Convenience
# ============================================================

.PHONY: list clean

list:
	@echo "Software checks (no hardware):"
	@echo "  make check       Build + clippy + doc"
	@echo "  make build-all   Build lib + all examples"
	@echo "  make clippy      Lint with zero warnings"
	@echo "  make doc         Generate docs"
	@echo "  make fmt         Check formatting"
	@echo ""
	@echo "Hardware tests (requires board):"
	@echo "  make probe-test  Run probe-rs test suite (run_tests.sh)"
	@echo "  make usb-test    Run USB standalone test (st-flash + USB)"
	@echo ""
	@echo "The suites (read from cargo):"
	@./run_tests.sh --list | sed 's/^/  /'

clean:
	$(CARGO) clean
