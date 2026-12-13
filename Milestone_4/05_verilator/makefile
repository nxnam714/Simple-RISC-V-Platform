# Local Verilator flow for Milestone 4 (Xcelium is not available on every machine).
# Mirrors ../03_sim/makefile; grading still uses 03_sim + Xcelium.
# Usage: make sim TEST=ISA_TEST CONFIG=5 | make all_configs | make lint

TOP              ?= tb_milestone4
VERILATOR        ?= verilator
TEST             ?= ISA_TEST
CONFIG           ?= 5
OBJ_DIR          ?= obj_dir_$(TEST)_c$(CONFIG)
MAX_CYCLES       ?= $(if $(filter ISA_TEST,$(TEST)),120000000,$(if $(filter MCU_TEST,$(TEST)),50000000,10000000))
IMEM_ADDR_WIDTH  ?= $(if $(filter ISA_TEST,$(TEST)),26,16)
DMEM_ADDR_WIDTH  ?= 14
GROUP_COUNT      := $(if $(filter ISA_TEST,$(TEST)),100,$(if $(filter MCU_TEST,$(TEST)),9,12))
SCORE_ARG        := $(if $(filter ISA_TEST MCU_TEST,$(TEST)),-DSCORE_POINTS=1.0)
# Note: tb_milestone4.sv updates group_seen with '=' in an always @(posedge clk) block while
# reading !group_seen in another always_ff @(posedge clk) block; leave QUIET_CYCLES at 0 in Verilator.
QUIET_ARG        :=

RTL_DIR          := $(abspath ../00_src)
BENCH_DIR        := $(abspath ../01_bench)
TEST_DIR         := $(abspath ../02_test)

ISA_TEST         := $(TEST_DIR)/isa_test/build/isa_test
HAZARD_TEST      := $(TEST_DIR)/isa_test/hazard_test/build/hazard_test
CHECK_REG        := $(TEST_DIR)/c_program/check_reg/build/check_reg
MCU_TEST         := $(TEST_DIR)/c_program/mcu_test/build/mcu_test
CHECK_TIMER      := $(TEST_DIR)/c_program/check_timer/build/check_timer
CHECK_SW_LED     := $(TEST_DIR)/c_program/check_sw_led/build/check_sw_led
CHECK_HEX        := $(TEST_DIR)/c_program/check_hex/build/check_hex
CHECK_GPIO       := $(TEST_DIR)/c_program/check_gpio/build/check_gpio
PROGRAMFILE      := $($(TEST))_1b.hex

RTL_FILES        := $(sort $(wildcard $(RTL_DIR)/*.sv))
BENCH_FILES      := $(BENCH_DIR)/tb_milestone4.sv

DEFS := -DMAX_CYCLES=$(MAX_CYCLES) -DIMEM_ADDR_WIDTH=$(IMEM_ADDR_WIDTH) \
        -DDMEM_ADDR_WIDTH=$(DMEM_ADDR_WIDTH) -DGROUP_COUNT=$(GROUP_COUNT) -DCONFIG=$(CONFIG) \
        -DPROGRAMFILE='"$(PROGRAMFILE)"' -DREPORT_FILE='"report_$(TEST)_c$(CONFIG).txt"' \
        $(QUIET_ARG) $(SCORE_ARG)

TESTS   := ISA_TEST MCU_TEST CHECK_REG CHECK_SW_LED CHECK_TIMER CHECK_HEX CHECK_GPIO
CONFIGS := 1 2 3 4 5

.PHONY: sim lint all_tests all_configs summary clean
sim:
	$(VERILATOR) --binary --sv --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -O2 \
		--top-module $(TOP) -I$(BENCH_DIR) $(DEFS) --Mdir $(OBJ_DIR) \
		$(RTL_FILES) $(BENCH_FILES) > build_$(TEST)_c$(CONFIG).log 2>&1 || { tail -40 build_$(TEST)_c$(CONFIG).log; exit 1; }
	./$(OBJ_DIR)/V$(TOP) > sim_$(TEST)_c$(CONFIG).log 2>&1; tail -20 sim_$(TEST)_c$(CONFIG).log

lint:
	$(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME --top-module milestone4 -DPROGRAMFILE='""' -DCONFIG=$(CONFIG) $(RTL_FILES)

all_tests:
	@for t in $(TESTS); do echo "=== $$t (CONFIG=$(CONFIG)) ==="; $(MAKE) --no-print-directory sim TEST=$$t CONFIG=$(CONFIG) | grep -E "RESULT|IPC|passed|STALL|TIMEOUT|accuracy"; done

all_configs:
	@for c in $(CONFIGS); do $(MAKE) --no-print-directory all_tests CONFIG=$$c; done

clean:
	rm -rf obj_dir_* *.log report_*.txt
