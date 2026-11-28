# HPS UART calculator

The PC sends one newline-delimited calculator request over UART. Choose where
the calculation runs at build time:

- **MMIO mode** (default): HPS validates the request, submits it to the FPGA
  mailbox through `/dev/mem`, waits for the RISC-V MCU, then returns the MCU
  result over UART. This requires the FPGA mailbox design and verified bridge
  addresses.
- **No-MMIO mode**: HPS calculates in C and returns the result over UART. It
  does not access `/dev/mem`, FPGA MMIO, the mailbox, or the RISC-V MCU.

Both programs accept signed 8-bit decimal operands (`-128` through `127`) and
operation `0` add, `1` subtract, `2` multiply, `3` signed divide (truncate
toward zero). Send:

```text
A B OP\n
```

They return `OK <sequence> <status> <result>\n`. Status `0` means success;
status `1` means division by zero, with result `0`. Malformed or out-of-range
requests return `ERR ...`. Sequence increments for each valid request.

## Build

From this directory:

```sh
make USE_MMIO=1
```

This is the default and builds `build/calculator_service-mmio` plus
`build/uart_echo`. The MMIO service requires a compatible FPGA mailbox image.

To build the self-calculating HPS version instead:

```sh
make USE_MMIO=0
```

This builds `build/calculator_service-no-mmio` plus `build/uart_echo`. It is
independent of FPGA mailbox addresses and is the mode to use when HPS should
perform the calculation itself.

The host build is useful for checking compilation but normally targets the
development PC CPU, not the HPS. For the simplest board install, copy the
selected `.c` file to HPS Linux and compile it there with:

```sh
# MMIO version
gcc -std=c11 -O2 -Wall -Wextra -Werror \
  -o calculator_service calculator_service.c

# No-MMIO version
gcc -std=c11 -O2 -Wall -Wextra -Werror \
  -o calculator_service calculator_service_no_mmio.c
```

## Run on HPS Linux

For **no-MMIO mode**, run:

```sh
./calculator_service --uart /dev/ttyS0
```

For **MMIO mode**, `--mailbox-address` takes the physical HPS address assigned
to this project's REQ_A/REQ_B/REQ_OP/REQ_SEQ mailbox. This is the same
single-address style used by the template `hps_calculator`, but its example
address is not automatically valid here: the FPGA address map must assign this
mailbox and the loaded MCU firmware must use this project's register protocol.

```sh
sudo ./calculator_service \
  --uart /dev/ttyS0 \
  --mailbox-address 0x<verified-physical-mailbox-address> \
  --timeout-ms 5000
```

For example, use `--mailbox-address 0xff206000` **only if** your generated
Platform Designer map confirms that exact physical address for this project's
mailbox. The template's `hps_calculator` uses a different COMMAND/RESPONSE/
CONTROL mailbox protocol and cannot be substituted for this app's
REQ_A/REQ_B/REQ_OP/REQ_SEQ protocol.

The previous separate-address form is also accepted:

```sh
sudo ./calculator_service \
  --uart /dev/ttyS0 \
  --bridge-base 0x<verified-bridge-base> \
  --bridge-span 0x<verified-bridge-span> \
  --mailbox-offset 0x<verified-mailbox-offset> \
  --timeout-ms 5000
```

Replace `/dev/ttyS0` with the actual HPS UART device. The DE10-Standard
USB-UART is often also the Linux console. If it is the console/getty UART,
login output will interfere with calculator traffic and the program will take
over that port. Disable the console/getty first, use a separate UART, or launch
the service through another access method such as SSH. Stop it with Ctrl-C.

On the PC, configure the corresponding serial port for 115200 baud, 8 data
bits, no parity, 1 stop bit, and no flow control. Send each request with a
newline, then read one response line. For example, `7 -2 3\n` should return
`OK 1 0 -3\n`.

The optional `uart_echo` program only returns received bytes; it does not
calculate and is not needed for either calculator mode.

## PC UART stress test

Install Python and pyserial on the PC:

```powershell
py -m pip install pyserial
py stress_test.py --scan
py stress_test.py COM3 --count 100
```

The script sends requests one at a time and compares returned results against
Python arithmetic, including signed operand boundaries, all four operations,
division by zero, and seeded random requests. Use `--quiet` to print only
progress. Run the stress test with either mode; MMIO mode verifies the MCU
path, while no-MMIO mode verifies HPS-side arithmetic and UART handling.
