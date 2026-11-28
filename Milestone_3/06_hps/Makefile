CC ?= cc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror
BUILD_DIR := build

USE_MMIO ?= 1
ifeq ($(USE_MMIO),1)
CALCULATOR_SOURCE := calculator_service.c
CALCULATOR_MODE := mmio
else ifeq ($(USE_MMIO),0)
CALCULATOR_SOURCE := calculator_service_no_mmio.c
CALCULATOR_MODE := no-mmio
else
$(error USE_MMIO must be 0 or 1)
endif

CALCULATOR_TARGET := $(BUILD_DIR)/calculator_service-$(CALCULATOR_MODE)

.PHONY: all clean
all: $(CALCULATOR_TARGET) $(BUILD_DIR)/uart_echo

$(BUILD_DIR):
	mkdir -p $@

$(CALCULATOR_TARGET): $(CALCULATOR_SOURCE) | $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $@ $<

$(BUILD_DIR)/uart_echo: uart_echo.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f calculator_service $(BUILD_DIR)/calculator_service $(BUILD_DIR)/calculator_service-mmio \
		$(BUILD_DIR)/calculator_service-no-mmio $(BUILD_DIR)/uart_echo
