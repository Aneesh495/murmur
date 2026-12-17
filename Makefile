GUILE ?= guile
CC ?= cc
SHARED_FLAGS := $(if $(filter Darwin,$(shell uname -s)),-dynamiclib,-shared -fPIC)
RUN = GUILE_AUTO_COMPILE=0 $(GUILE) --no-auto-compile -L src -L tests
.DEFAULT_GOAL := all

.PHONY: all build native test compiled-test check verify accounting bench demo clean
all: build

native: .cache/native/fingerprint.so

.cache/native/fingerprint.so: native/fingerprint.c
	mkdir -p .cache/native
	$(CC) $(CPPFLAGS) -std=c11 -Wall -Wextra -Werror -O2 $(CFLAGS) $(SHARED_FLAGS) $< $(LDFLAGS) -o $@

build: native
	$(RUN) scripts/build.scm

test: native
	$(RUN) tests/run.scm

compiled-test: build
	GUILE_LOAD_COMPILED_PATH="$(CURDIR)/.cache/compiled" MURMUR_TEST_REPORT=build/scheme-compiled-tests.json $(RUN) tests/run.scm

check: build test

verify:
	python3 tests/evidence_reports.py
	python3 scripts/evidence.py begin
	$(MAKE) check compiled-test
	python3 tests/native_abi.py
	python3 tests/identity.py
	python3 tests/acceptance.py
	python3 tests/commands.py
	python3 tests/malformed.py
	python3 tests/signals.py
	node tests/review.test.cjs
	node --test tests/review-selection.test.cjs
	python3 tests/examples.py
	python3 tests/interrupt.py
	python3 tests/review_html.py
	python3 scripts/check_tree.py
	python3 scripts/evidence.py finish
	python3 scripts/accounting.py

bench: build
	python3 scripts/benchmark.py

accounting:
	python3 scripts/accounting.py

demo: build
	mkdir -p build
	@if [ -d build/demo ]; then bin/murmur verify build/demo/review; else bin/murmur demo build/demo; fi

clean:
	rm -rf .cache/compiled .cache/native
