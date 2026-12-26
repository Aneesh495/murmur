GUILE ?= guile
RUN = GUILE_AUTO_COMPILE=0 $(GUILE) --no-auto-compile -L src -L tests
.DEFAULT_GOAL := verify
.PHONY: test verify demo
test:
	$(RUN) -c '(use-modules (test)) (primitive-load "tests/unit/symbolic-timeline.scm") (finish-tests)'
verify: test
	python3 scripts/test_symbolic_study.py "$(CURDIR)" "$(GUILE)"
demo:
	$(RUN) scripts/symbolic-study.scm compose a,0,3 b,10,12 -- 1,4
