# Optional local configuration override included by 03_sim/makefile (-include local.mk).
# Select configuration 1..5 with: make sim TEST=MCU_TEST WAVE=NONE CONFIG=3
CONFIG ?= 5
OUTPUT_ARG += +define+CONFIG=$(CONFIG)
