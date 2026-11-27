#!/usr/bin/env python3
"""Send deterministic calculator requests and compare returned MCU results."""

import argparse
import random
import re
import sys
import time

try:
    import serial
    from serial.tools import list_ports
except ImportError:
    serial = None
    list_ports = None


RESPONSE_PATTERN = re.compile(rb"OK ([1-9][0-9]*) ([0-2]) (-?[0-9]+)\r?\n$")
EDGE_VALUES = (-128, -127, -100, -7, -1, 0, 1, 2, 7, 63, 100, 126, 127)


def expected_result(a: int, b: int, operation: int) -> str:
    if operation == 0:
        return str(a + b)
    if operation == 1:
        return str(a - b)
    if operation == 2:
        return str(a * b)
    if b == 0:
        return "DIV0"
    quotient = abs(a) // abs(b)
    if (a < 0) != (b < 0):
        quotient = -quotient
    return str(quotient)


def make_cases(count: int, seed: int) -> list[tuple[int, int, int]]:
    rng = random.Random(seed)
    cases = []
    for index in range(count):
        operation = index % 4
        if index < len(EDGE_VALUES) * 2:
            a = EDGE_VALUES[index % len(EDGE_VALUES)]
            b = EDGE_VALUES[(index // len(EDGE_VALUES) + index) % len(EDGE_VALUES)]
            if operation == 3 and index % 5 == 0:
                b = 0
        else:
            a = rng.randint(-128, 127)
            b = rng.randint(-128, 127)
            if operation == 3 and index % 5 == 0:
                b = 0
        cases.append((a, b, operation))
    return cases


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Send calculator requests and compare the MCU result returned by HPS."
    )
    parser.add_argument(
        "port",
        nargs="?",
        help="serial port, e.g. COM3 on Windows or /dev/ttyUSB0",
    )
    parser.add_argument(
        "--scan",
        action="store_true",
        help="list available serial ports and exit",
    )
    parser.add_argument("--count", type=int, default=100, help="number of requests (default: 100)")
    parser.add_argument("--baud", type=int, default=115200, help="UART baud rate (default: 115200)")
    parser.add_argument("--timeout", type=float, default=7.0, help="per-request response timeout in seconds")
    parser.add_argument("--seed", type=int, default=20261127, help="random test seed")
    parser.add_argument(
        "--quiet",
        action="store_true",
        help="print only final progress/failure summary instead of each expected result",
    )
    return parser.parse_args()


def scan_serial_ports() -> int:
    if list_ports is None:
        print("Missing pyserial. Install it with: python -m pip install pyserial", file=sys.stderr)
        return 2

    ports = list_ports.comports()
    if not ports:
        print("No serial ports found. Connect the board and check its USB-UART driver.")
        return 1

    print("Available serial ports:")
    for port in ports:
        description = port.description or "Unknown device"
        print(f"  {port.device}: {description}")
    return 0


def main() -> int:
    args = parse_args()
    if serial is None:
        print("Missing pyserial. Install it with: python -m pip install pyserial", file=sys.stderr)
        return 2
    if args.scan:
        return scan_serial_ports()
    if args.port is None:
        print("Specify a serial port or use --scan.", file=sys.stderr)
        return 2
    if args.count <= 0 or args.timeout <= 0 or args.baud <= 0:
        print("count, timeout, and baud must be positive", file=sys.stderr)
        return 2

    cases = make_cases(args.count, args.seed)
    completed = 0
    previous_sequence = None

    try:
        with serial.Serial(
            args.port,
            args.baud,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=args.timeout,
            write_timeout=args.timeout,
        ) as port:
            port.reset_input_buffer()
            port.reset_output_buffer()

            for index, (a, b, operation) in enumerate(cases, start=1):
                request = f"{a} {b} {operation}\n".encode("ascii")
                port.write(request)
                port.flush()

                response = port.readline()
                if not response:
                    raise TimeoutError(
                        f"case {index}/{args.count}: timed out waiting for HPS result response"
                    )
                if response.startswith(b"ERR "):
                    raise RuntimeError(
                        f"case {index}/{args.count}: HPS rejected/failed request: "
                        f"{response.decode('ascii', errors='replace').rstrip()}"
                    )

                match = RESPONSE_PATTERN.fullmatch(response)
                if match is None:
                    raise RuntimeError(
                        f"case {index}/{args.count}: invalid UART response "
                        f"{response!r}; expected 'OK <sequence> <status> <result>\\n'"
                    )

                sequence = int(match.group(1))
                status = int(match.group(2))
                actual_result = int(match.group(3))
                if previous_sequence is not None:
                    expected_sequence = (previous_sequence + 1) & 0xFFFFFFFF
                    if expected_sequence == 0:
                        expected_sequence = 1
                    if sequence != expected_sequence:
                        raise RuntimeError(
                            f"case {index}/{args.count}: sequence jumped from "
                            f"{previous_sequence} to {sequence}, expected {expected_sequence}"
                        )
                expected_result_text = expected_result(a, b, operation)
                if expected_result_text == "DIV0":
                    if status != 1 or actual_result != 0:
                        raise RuntimeError(
                            f"case {index}/{args.count}: expected DIV0 status=1 result=0, "
                            f"got status={status} result={actual_result}"
                        )
                else:
                    expected_value = int(expected_result_text)
                    if status != 0 or actual_result != expected_value:
                        raise RuntimeError(
                            f"case {index}/{args.count}: {a} {b} {operation} expected "
                            f"status=0 result={expected_value}, got "
                            f"status={status} result={actual_result}"
                        )

                previous_sequence = sequence
                completed += 1

                if not args.quiet:
                    print(
                        f"{index:03d}/{args.count}: {a} {b} {operation} "
                        f"-> {actual_result} (status={status}, seq={sequence}) PASS"
                    )
                elif completed % 10 == 0 or completed == args.count:
                    print(f"Completed {completed}/{args.count} requests")
                time.sleep(0.01)
    except (OSError, RuntimeError, TimeoutError) as error:
        print(f"FAIL after {completed}/{args.count} requests: {error}", file=sys.stderr)
        return 1

    print(
        f"PASS: all {completed} requests matched the Python reference, including status checks."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
