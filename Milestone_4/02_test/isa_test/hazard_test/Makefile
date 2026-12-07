RISCV_CC      ?= riscv64-unknown-elf-gcc
RISCV_OBJCOPY ?= riscv64-unknown-elf-objcopy
B             := build
all: $(B)/hazard_test_1b.hex $(B)/hazard_test_4b.hex
$(B)/hazard_test.elf: src/hazard_test.S
	mkdir -p $(B)
	$(RISCV_CC) -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x80000000 -Wl,-e,_start -Wl,--no-relax -o $@ $<
$(B)/hazard_test.bin: $(B)/hazard_test.elf
	$(RISCV_OBJCOPY) -O binary --only-section=.text $< $@
$(B)/hazard_test_1b.hex: $(B)/hazard_test.bin
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@
$(B)/hazard_test_4b.hex: $(B)/hazard_test.bin
	od -An -v -tx4 -w4 $< | tr -d ' ' > $@
clean:
	rm -rf $(B)
