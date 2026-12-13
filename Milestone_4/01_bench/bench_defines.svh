`ifndef BENCH_DEFINES_SVH
    `define BENCH_DEFINES_SVH

    `define CLK_DUR 20
    `define RST_DUR 100

    `ifndef MAX_CYCLES
        `define MAX_CYCLES 2_000_000
    `endif

    `define TIMEOUT (longint'(`RST_DUR) + longint'(`CLK_DUR) * (longint'(`MAX_CYCLES) + 1000))

    `ifdef WAVE_START_TIME
        `define WAVE_START 64'd`WAVE_START_TIME
    `else
        `define WAVE_START 64'd0
    `endif

    `ifdef WAVE_STOP_TIME
        `define WAVE_STOP 64'd`WAVE_STOP_TIME
    `else
        `define WAVE_STOP `TIMEOUT
    `endif

    `ifndef REPORT_FILE
        `define REPORT_FILE "test_report.txt"
    `endif

    `ifndef GROUP_COUNT
        `define GROUP_COUNT 12
    `endif

    `ifndef STALL_CYCLES
        `define STALL_CYCLES 2000
    `endif

    `ifndef PIN_WINDOW
        `define PIN_WINDOW 64
    `endif

    `ifndef QUIET_CYCLES
        `define QUIET_CYCLES 0
    `endif

    `ifndef RATE_TOL
        `define RATE_TOL 64
    `endif

`endif
