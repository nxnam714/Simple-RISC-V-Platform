`timescale 1ns / 1ps
`include "bench_defines.svh"

module tb_milestone4;

`include "tlib.svh"

localparam logic [6:0] EVENT_CASE        = 7'h01 ;
localparam logic [6:0] EVENT_SET_SW      = 7'h60 ;
localparam logic [6:0] EVENT_SET_KEY     = 7'h61 ;
localparam logic [6:0] EVENT_CHECK_LED   = 7'h62 ;
localparam logic [6:0] EVENT_CHECK_HEX   = 7'h63 ;
localparam logic [6:0] EVENT_SET_GPIO    = 7'h65 ;
localparam logic [6:0] EVENT_CHECK_GPIO  = 7'h66 ;
localparam logic [6:0] EVENT_TIMER_MARK  = 7'h72 ;
localparam logic [6:0] EVENT_TIMER_RATE  = 7'h73 ;
localparam logic [6:0] EVENT_GROUP_BEGIN = 7'h7C ;
localparam logic [6:0] EVENT_GROUP       = 7'h7D ;
localparam logic [6:0] EVENT_SUMMARY     = 7'h7F ;
localparam int         GROUP_COUNT       = `GROUP_COUNT ;

logic        clk                ;
logic        rstn               ;
logic [ 9:0] tb_dut_sw          ;
logic [ 3:0] tb_dut_key         ;
logic [31:0] dut_tb_led [3]     ;
logic [ 6:0] dut_tb_hex [8]     ;
logic [31:0] tb_dut_gpio_in     ;
logic [31:0] dut_tb_gpio_out    ;
logic [31:0] dut_tb_gpio_dir    ;
logic [31:0] tb_gpio_drive      ;
logic        dut_tb_event_valid ;
logic [31:0] dut_tb_event_data  ;
logic        dut_tb_print_valid ;
logic [ 7:0] dut_tb_print_char  ;
logic        dut_tb_halt        ;
logic        dut_tb_db_valid    ;
logic        dut_tb_db_branch   ;
logic        dut_tb_db_mispred  ;

logic        event_new          ;
logic        event_valid_q      ;
logic [31:0] event_data_q       ;
logic        print_new          ;
logic        print_valid_q      ;
logic [ 7:0] print_char_q       ;
logic        event_fail         ;
logic [ 6:0] event_code         ;
logic [23:0] event_payload      ;
logic [ 7:0] current_group      ;
logic [15:0] observed_half      ;
logic [31:0] observed_word      ;
logic [31:0] observed_mask      ;
logic        halt_latched       ;

localparam int PIN_QUEUE         = 64 ;
logic [ 6:0] pend_kind    [PIN_QUEUE] ;
logic [23:0] pend_payload [PIN_QUEUE] ;
logic [ 7:0] pend_group   [PIN_QUEUE] ;
int          pend_left    [PIN_QUEUE] ;
time         pend_time    [PIN_QUEUE] ;
logic [15:0] pin_observed ;
logic [15:0] pin_expected ;

int          report_fd          ;
string       print_line         ;
longint      cycle_count        ;
longint      instr_count        ;
int          case_pass          ;
int          case_fail          ;
int          case_total         ;
int          pin_fail           ;
int          rate_fail          ;
longint      rate_mark          [2] ;
longint      rate_cycles        ;
int          groups_reported    ;
int          console_pass_lines ;
int          console_fail_lines ;
logic        summary_seen       ;
logic        group_case_fail    ;
logic        row_pin_fail       ;
logic        row_verdict_fail   ;
logic        group_program_pass [256] ;
logic        group_seen         [256] ;
logic        group_pin_fail     [256] ;
longint      branch_count       ;
longint      mispred_count      ;
longint      idle_cycles        ;
longint      last_retire_cycle  ;
logic        stalled            ;
longint      stall_cycle        ;
longint      quiet_cycles       ;
logic        quiet_stop         ;

initial tsk_clk_gen(clk, `CLK_DUR)   ;
initial tsk_rstn_gen(rstn, `RST_DUR) ;
initial tsk_timeout(`TIMEOUT)        ;
initial $timeformat(-9, 0, " ns", 0) ;

milestone4 u_dut (
    .i_clk         (clk                ),
    .i_rstn        (rstn               ),
    .i_sw          ({8'd0, tb_dut_sw}  ),
    .i_key         (tb_dut_key         ),
    .o_ledr        (dut_tb_led[0]      ),
    .o_ledg        (dut_tb_led[1]      ),
    .o_ledb        (dut_tb_led[2]      ),
    .o_hex0        (dut_tb_hex[0]      ),
    .o_hex1        (dut_tb_hex[1]      ),
    .o_hex2        (dut_tb_hex[2]      ),
    .o_hex3        (dut_tb_hex[3]      ),
    .o_hex4        (dut_tb_hex[4]      ),
    .o_hex5        (dut_tb_hex[5]      ),
    .o_hex6        (dut_tb_hex[6]      ),
    .o_hex7        (dut_tb_hex[7]      ),
    .i_gpio_in     (tb_dut_gpio_in     ),
    .o_gpio_out    (dut_tb_gpio_out    ),
    .o_gpio_dir    (dut_tb_gpio_dir    ),
    .o_event_valid (dut_tb_event_valid ),
    .o_event_data  (dut_tb_event_data  ),
    .o_print_valid (dut_tb_print_valid ),
    .o_print_char  (dut_tb_print_char  ),
    .o_halt        (dut_tb_halt        ),
    .o_db_valid    (dut_tb_db_valid    ),
    .o_db_branch   (dut_tb_db_branch   ),
    .o_db_mispred  (dut_tb_db_mispred  )
);

task automatic tsk_report(input string text);
    $display("%s", text) ;
    if (report_fd != 0) $fdisplay(report_fd, "%s", text) ;
endtask

initial begin
    report_fd = $fopen(`REPORT_FILE, "w") ;
    if (report_fd == 0) $display("Cannot open report file = %s", `REPORT_FILE) ;
end

`ifdef WAVE_SHM
initial begin
    if (`WAVE_STOP < `WAVE_START) $fatal(1, "WAVE_STOP_TIME = %0d is earlier than WAVE_START_TIME = %0d", `WAVE_STOP, `WAVE_START) ;
    $shm_open(`SHM_FILE) ;
    if (`WAVE_START > 0) #(`WAVE_START) ;
    $shm_probe(tb_milestone4, "AS") ;
    #(`WAVE_STOP - `WAVE_START) ;
    $shm_close ;
end
`endif

always_ff @(posedge clk) begin
    event_valid_q <= rstn && dut_tb_event_valid ;
    event_data_q  <= dut_tb_event_data  ;
    print_valid_q <= rstn && dut_tb_print_valid ;
    print_char_q  <= dut_tb_print_char  ;
end

assign event_new = dut_tb_event_valid && !(event_valid_q && (event_data_q === dut_tb_event_data)) ;
assign print_new = dut_tb_print_valid && !(print_valid_q && (print_char_q === dut_tb_print_char)) ;

assign event_fail    = dut_tb_event_data[31]    ;
assign event_code    = dut_tb_event_data[30:24] ;
assign event_payload = dut_tb_event_data[23:0]  ;

assign tb_dut_gpio_in = (dut_tb_gpio_dir& dut_tb_gpio_out) | (~dut_tb_gpio_dir& tb_gpio_drive) ;

always_ff @(posedge clk) begin
    if (!rstn) begin
        cycle_count <= 0 ;
        instr_count <= 0 ;
    end
    else begin
        cycle_count <= cycle_count + 1 ;
        if (dut_tb_db_valid) instr_count <= instr_count + 1 ;
    end
end

always_ff @(posedge clk or negedge rstn) begin
    if      (!rstn) halt_latched <= 1'b0 ;
    else if (dut_tb_halt ) halt_latched <= 1'b1 ;
end

always_ff @(posedge clk) begin
    if (!rstn) begin
        branch_count      <= 0 ;
        mispred_count     <= 0 ;
        idle_cycles       <= 0 ;
        quiet_cycles      <= 0 ;
        last_retire_cycle <= 0 ;
    end
    else begin
        if (dut_tb_db_valid && dut_tb_db_branch  )      branch_count  <= branch_count + 1 ;
        if (dut_tb_db_valid && dut_tb_db_mispred )      mispred_count <= mispred_count + 1 ;
        quiet_cycles <= (event_new && (event_code == EVENT_GROUP) && !group_seen[event_payload[7:0]]) ? 0 : quiet_cycles + 1 ;
        if (dut_tb_db_valid) begin
            idle_cycles       <= 0 ;
            last_retire_cycle <= cycle_count ;
        end
        else idle_cycles <= idle_cycles + 1 ;
    end
end

initial begin
    stalled     = 1'b0 ;
    quiet_stop  = 1'b0 ;
    stall_cycle = 0   ;
end

initial begin
    tb_dut_sw      = 10'd0 ;
    tb_dut_key     = 4'hF  ;
    tb_gpio_drive  = 32'd0 ;
end

always @(posedge clk) begin
    if (rstn && event_new) begin
        if (event_code == EVENT_SET_SW ) tb_dut_sw  <= event_payload[9:0] ;
        if (event_code == EVENT_SET_KEY) tb_dut_key <= ~event_payload[3:0] ;
        if (event_code == EVENT_SET_GPIO) begin
            if (event_payload[16]) tb_gpio_drive[31:16] <= event_payload[15:0] ;
            else                   tb_gpio_drive[15: 0] <= event_payload[15:0] ;
        end
    end
end

task automatic tsk_pin_look(input int slot, output bit match);
    logic [23:0] payload ;
    payload = pend_payload[slot] ;
    case (pend_kind[slot])
        EVENT_CHECK_LED: begin
            observed_word = (payload[18:17] < 3) ? dut_tb_led[payload[18:17]] : 32'hx ;
            observed_mask = (payload[18:17] == 0) ? 32'h0003_FFFF : (payload[18:17] == 1) ? 32'h0000_00FF : 32'h0000_0001 ;
            observed_mask = payload[16] ? (observed_mask >> 16) : observed_mask ;
            pin_observed  = (payload[16] ? observed_word[31:16] : observed_word[15:0]) & observed_mask[15:0] ;
            pin_expected  = payload[15:0] & observed_mask[15:0] ;
        end
        EVENT_CHECK_HEX: begin
            pin_observed = {9'd0, dut_tb_hex[payload[10:8]]} ;
            pin_expected = {9'd0, ~payload[6:0]}             ;
        end
        default: begin
            observed_word = payload[17] ? dut_tb_gpio_dir : dut_tb_gpio_out ;
            pin_observed  = payload[16] ? observed_word[31:16] : observed_word[15:0] ;
            pin_expected  = payload[15:0] ;
        end
    endcase
    match = (pin_observed === pin_expected) ;
endtask

task automatic tsk_pin_fail(input int slot);
    logic [23:0] payload ;
    payload = pend_payload[slot] ;
    pin_fail++ ;
    group_pin_fail[pend_group[slot]] = 1'b1 ;
    row_pin_fail = 1'b1 ;
    case (pend_kind[slot])
        EVENT_CHECK_LED: begin 
            tsk_report($sformatf("ERROR  LED%s pins [%0d:%0d] at %0t: expected = 0x%04h, observed = 0x%04h",
                (payload[18:17] == 0) ? "R" : (payload[18:17] == 1) ? "G" : "B",
                payload[16] ? 31 : 15, payload[16] ? 16 : 0, pend_time[slot], pin_expected, pin_observed)) ;
        end
        EVENT_CHECK_HEX: begin
            tsk_report($sformatf("ERROR  HEX%0d pins at %0t: expected = 0x%02h, observed = 0x%02h",
            payload[10:8], pend_time[slot], pin_expected[6:0], pin_observed[6:0])) ;
        end
        default: begin
            tsk_report($sformatf("ERROR  %s [%0d:%0d] at %0t: expected = 0x%04h, observed = 0x%04h",
                payload[17] ? "o_gpio_dir" : "o_gpio_out", payload[16] ? 31 : 15, payload[16] ? 16 : 0,
                pend_time[slot], pin_expected, pin_observed)) ;
        end
    endcase
endtask

task automatic tsk_pin_add(input logic [6:0] kind);
    for (int slot = 0; slot < PIN_QUEUE; slot++) begin
        if (pend_kind[slot] == 7'd0) begin
            pend_kind[slot]    = kind          ;
            pend_payload[slot] = event_payload ;
            pend_group[slot]   = current_group ;
            pend_left[slot]    = `PIN_WINDOW   ;
            pend_time[slot]    = $time         ;
            return ;
        end
    end
    $display("ERROR  too many output checks at the same time, one is lost") ;
    pin_fail++ ;
endtask

task automatic tsk_pin_poll(input bit last);
    bit match ;
    for (int slot = 0; slot < PIN_QUEUE; slot++) begin
        if (pend_kind[slot] != 7'd0) begin
            tsk_pin_look(slot, match) ;
            if (match) begin
                pend_kind[slot] = 7'd0 ;
            end
            else if (last || (pend_left[slot] == 0)) begin
                tsk_pin_fail(slot) ;
                pend_kind[slot] = 7'd0 ;
            end
            else pend_left[slot]-- ;
        end
    end
endtask

initial begin
    for (int slot = 0; slot < PIN_QUEUE; slot++) pend_kind[slot] = 7'd0 ;
    case_pass       = 0    ;
    case_fail       = 0    ;
    case_total      = 0    ;
    pin_fail        = 0    ;
    rate_fail       = 0    ;
    rate_mark[0]    = 0    ;
    rate_mark[1]    = 0    ;
    groups_reported = 0    ;
    summary_seen    = 1'b0 ;
    group_case_fail = 1'b0 ;
    row_pin_fail    = 1'b0 ;
    current_group   = 8'd0 ;
    for (int index = 0; index < 256; index++) begin
        group_program_pass[index] = 1'b0 ;
        group_seen[index]         = 1'b0 ;
        group_pin_fail[index]     = 1'b0 ;
    end
end

always @(posedge clk) begin
    if (rstn && event_new) begin
        case (event_code)
            EVENT_CASE: begin
                if (event_fail) begin
                    case_fail++ ;
                    group_case_fail = 1'b1 ;
                end
                else            case_pass++ ;
            end

            EVENT_TIMER_MARK: rate_mark[event_payload[0]] = cycle_count ;

            EVENT_TIMER_RATE: begin
                rate_cycles = rate_mark[1] - rate_mark[0] ;
                if ((longint'(event_payload) + `RATE_TOL + (rate_cycles / 16) < rate_cycles) || (longint'(event_payload) > rate_cycles + `RATE_TOL + (rate_cycles / 16))) begin
                    rate_fail++ ;
                    row_pin_fail                  = 1'b1 ;
                    group_pin_fail[current_group] = 1'b1 ;
                    $display("ERROR  timer counted %0d in %0d clock cycles", event_payload, rate_cycles) ;
                end
            end

            EVENT_GROUP_BEGIN: current_group = event_payload[7:0] ;

            EVENT_CHECK_LED:  tsk_pin_add(event_code) ;
            EVENT_CHECK_HEX:  tsk_pin_add(event_code) ;
            EVENT_CHECK_GPIO: tsk_pin_add(event_code) ;

            EVENT_GROUP: begin
                groups_reported++ ;
                group_seen[event_payload[7:0]]         = 1'b1        ;
                group_program_pass[event_payload[7:0]] = !event_fail && !group_case_fail ;
                group_case_fail = 1'b0 ;
            end

            EVENT_SUMMARY: begin
                case_total   = event_payload ;
                summary_seen = 1'b1          ;
            end

            default: ;
        endcase
    end
    tsk_pin_poll(1'b0) ;
end

function automatic string fn_row(input string text);
    string stamp ;
    string line  ;
    if (text.len() >= 72)                       return $sformatf("%s    %0t", text, $time) ;
    stamp = $sformatf("%0t", $time) ;
    line  = text ;
    while ((line.len() + stamp.len()) < 84)     line = {line, " "} ;
    return {line, stamp} ;
endfunction

function automatic bit fn_contains(input string text, input string word);
    for (int index = 0; index + word.len() <= text.len(); index++) begin
        if (text.substr(index, index + word.len() - 1) == word) return 1'b1 ;
    end
    return 1'b0 ;
endfunction

initial begin
    print_line         = "" ;
    console_pass_lines = 0  ;
    console_fail_lines = 0  ;
end

always @(posedge clk) begin
    if (rstn && print_new) begin
        if (dut_tb_print_char == 8'h0A) begin
            if ((print_line.len() >= 3) && (print_line[0] == "@")) begin
                row_verdict_fail = (print_line[1] == "F") || ((print_line[1] == "G") ? group_pin_fail[current_group] : row_pin_fail) ;
                print_line       = {row_verdict_fail ? "FAIL    " : "PASS    ", print_line.substr(3, print_line.len() - 1)} ;
                row_pin_fail     = 1'b0 ;
            end
            if ((print_line.len() >= 4) && (print_line.substr(0, 3) == "PASS"))
                tsk_report(fn_row(print_line)) ;
            else if ((print_line.len() >= 4) && (print_line.substr(0, 3) == "FAIL"))
                tsk_report(fn_row(print_line)) ;
            else
                tsk_report(print_line) ;
            if (fn_contains(print_line, "PASS")) console_pass_lines++ ;
            if (fn_contains(print_line, "FAIL")) console_fail_lines++ ;
            print_line = "" ;
        end
        else if (dut_tb_print_char != 8'h0D) begin
            print_line = {print_line, string'(dut_tb_print_char)} ;
            if (print_line.len() >= 1000) begin
                tsk_report(print_line) ;
                print_line = "" ;
            end
        end
    end
end

initial begin
    automatic logic timed_out     = 1'b0 ;
    automatic int   groups_passed = 0    ;
    automatic int   failures      = 0    ;
    automatic real  ipc                  ;

    @(posedge rstn) ;
    forever begin
        @(negedge clk) ;
        if (halt_latched) break ;
        if (cycle_count >= `MAX_CYCLES) begin
            timed_out = 1'b1 ;
            break ;
        end
        if ((`QUIET_CYCLES > 0) && (quiet_cycles >= `QUIET_CYCLES)) begin
            timed_out  = 1'b1 ;
            quiet_stop = 1'b1 ;
            break ;
        end
        if (idle_cycles >= `STALL_CYCLES) begin
            stalled     = 1'b1        ;
            stall_cycle = cycle_count ;
            break ;
        end
    end

    tsk_pin_poll(1'b1) ;

    ipc = (cycle_count > 0) ? real'(instr_count) / real'(cycle_count) : 0.0 ;

    tsk_report("")                                                     ;
    tsk_report("============================================================") ;
    tsk_report("SIMULATION SUMMARY")                                   ;
    tsk_report("============================================================") ;
    if (timed_out || stalled) begin
        if (stalled) begin
            tsk_report($sformatf("STALL: no instruction retired for %0d cycles, stopped at cycle = %0d", `STALL_CYCLES, stall_cycle)) ;
            tsk_report($sformatf("The last instruction retired at cycle = %0d. Check for a pipeline deadlock (stall or flush that never ends).", last_retire_cycle)) ;
        end
        else begin
            tsk_report($sformatf("TIMEOUT after cycles = %0d", cycle_count)) ;
            if (quiet_stop) tsk_report($sformatf("No new check group finished for %0d cycles: the program runs the wrong instructions.", `QUIET_CYCLES)) ;
            tsk_report("The program never finished. Check the core, the bus, and that DMEM starts at 0x8400_0000.") ;
        end
        if (current_group != 0) begin
            for (int index = 1; index <= GROUP_COUNT; index++) if (group_seen[index] && group_program_pass[index] && !group_pin_fail[index]) groups_passed++ ;
            tsk_report($sformatf("The program stopped inside group = %0d", current_group)) ;
            tsk_report($sformatf("Check groups passed  = %0d/%0d", groups_passed, GROUP_COUNT)) ;
        end
        failures++ ;
    end

    if (summary_seen) begin
        for (int index = 1; index <= GROUP_COUNT; index++) begin
            if (group_seen[index] && group_program_pass[index] && !group_pin_fail[index]) groups_passed++ ;
            else if (!group_seen[index]) tsk_report($sformatf("Group %0d never reported a result", index)) ;
            else tsk_report($sformatf("Group %0d failed", index)) ;
        end
        if ((case_pass + case_fail) != case_total) begin
            tsk_report($sformatf("Case count mismatch: observed = %0d, expected = %0d", case_pass + case_fail, case_total)) ;
            failures++ ;
        end
        if (groups_reported != GROUP_COUNT) begin
            tsk_report($sformatf("Group count mismatch: observed = %0d, expected = %0d", groups_reported, GROUP_COUNT)) ;
            failures++ ;
        end
        tsk_report($sformatf("Check groups passed  = %0d/%0d", groups_passed, GROUP_COUNT)) ;
        tsk_report($sformatf("Cases passed         = %0d/%0d", case_pass, case_total))      ;
        if (groups_passed != GROUP_COUNT) failures++ ;
        if (case_fail != 0) failures++ ;
    end
    else if (!timed_out && !stalled) begin
        tsk_report($sformatf("Checks passed        = %0d/%0d", console_pass_lines, console_pass_lines + console_fail_lines)) ;
        if ((console_pass_lines == 0) || (console_fail_lines != 0)) failures++ ;
        if (pin_fail != 0) failures++ ;
        if (rate_fail != 0) failures++ ;
    end

    tsk_report($sformatf("Total cycles         = %0d", cycle_count))  ;
    tsk_report($sformatf("Total instructions   = %0d", instr_count))  ;
    tsk_report($sformatf("IPC                  = %.4f", ipc))         ;
    tsk_report($sformatf("Total branches/jumps = %0d", branch_count)) ;
    tsk_report($sformatf("Mispredictions       = %0d", mispred_count)) ;
    if (branch_count > 0) tsk_report($sformatf("Prediction accuracy  = %.2f %%", 100.0 * real'(branch_count - mispred_count) / real'(branch_count))) ;
    else                  tsk_report("Prediction accuracy  = n/a") ;
`ifdef SCORE_POINTS
    begin
        automatic int groups_scored = 0 ;
        for (int index = 1; index <= GROUP_COUNT; index++) if (group_seen[index] && group_program_pass[index] && !group_pin_fail[index]) groups_scored++ ;
        tsk_report($sformatf("SCORE                = %.2f / %.2f", (`SCORE_POINTS * groups_scored) / GROUP_COUNT, real'(`SCORE_POINTS))) ;
    end
`endif
    if (failures == 0) tsk_report("RESULT = PASS") ;
    else               tsk_report("RESULT = FAIL") ;
    tsk_report("============================================================") ;
    if (report_fd != 0) $fclose(report_fd) ;

    if (failures != 0) $fatal(1, "Simulation failed") ;
    $finish ;
end

endmodule

