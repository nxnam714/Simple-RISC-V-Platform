# Board clock (DE10-Standard / DE2: 50 MHz). The MCU is driven directly by this clock,
# so it is also the clock that drives the top module. Tighten the period to find fmax.
create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]

derive_pll_clocks
derive_clock_uncertainty

# Asynchronous / human-speed inputs and outputs are not timed against the core clock.
set_false_path -from [get_ports {SW[*] KEY[*] GPIO[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX*[*] GPIO[*]}]
