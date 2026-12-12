# Reproducible flow. Each target regenerates its files under reports/.
# Needs the tools in scripts/setup_ubuntu.sh; set RISCV_TESTS=/path to relocate the ISA tests.
PY ?= python3
PYTEST = $(PY) -m pytest -p no:cacheprovider

.PHONY: all clean env lint unit isa faults demo corner campaign coverage redundancy synth gate report
all: env lint unit isa faults demo corner campaign coverage redundancy synth gate report

env:
	scripts/check_env.sh
lint:
	mkdir -p reports
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSED -Irtl --top-module fpga_top $$(find rtl -name "*.sv" | sort) > reports/lint.txt 2>&1; echo "verilator exit=$$?" >> reports/lint.txt
	tail -n 3 reports/lint.txt
unit:
	$(PYTEST) -q verification/cocotb/test_units.py > reports/unit_tests.txt
	grep -h RESULT build/unit/*/sim.log | sed "s/.*RESULT/RESULT/" > reports/ecc_unit_results.txt
	tail -n 1 reports/unit_tests.txt
isa:
	$(PY) scripts/run_isa.py > reports/isa_regression.txt
	tail -n 1 reports/isa_regression.txt
faults:
	$(PYTEST) -q verification/testbench/test_faults.py > reports/fault_tests.txt
	tail -n 1 reports/fault_tests.txt
demo:
	$(PY) scripts/demo.py
corner:
	$(PY) scripts/corner.py
campaign:
	$(PY) scripts/fault_campaign.py --trials 1000
coverage:
	$(PY) scripts/coverage_report.py
redundancy:
	$(PY) scripts/check_redundancy.py
synth:
	$(PY) scripts/synth.py
gate:
	$(PY) -u scripts/gatesim.py
report:
	$(PY) scripts/make_metrics.py
clean:
	$(RM) -r build
