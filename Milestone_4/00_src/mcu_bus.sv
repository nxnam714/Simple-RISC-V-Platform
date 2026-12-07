// Simple single-master bus with synchronous read data.
//   0x8400_0000 - 0x8400_3FFF  DMEM
//   0x4000_0000 - 0x4000_0FFF  LED       0x4000_1000 - 0x4000_1FFF  HEX
//   0x4000_2000 - 0x4000_2FFF  SW        0x4000_3000 - 0x4000_3FFF  KEY
//   0x4000_4000 - 0x4000_4FFF  Timer     0x4000_5000 - 0x4000_5FFF  GPIO
//   0x4000_F000 - 0x4000_FFFF  Testbench device
//   anything else (incl. reserved)  unmapped: reads 0, writes ignored
// A read request in cycle t returns its data in cycle t+1. Every device holds its read
// data while its read enable is low, so the bus only needs to remember which device was
// addressed (sel_q) to steer the data in the following cycle.
module mcu_bus (
    input  logic        i_clk         ,
    input  logic        i_rstn        ,
    // Processor load/store port (MEM stage)
    input  logic [31:0] i_core_addr   ,
    input  logic        i_core_rden   ,
    input  logic        i_core_wren   ,
    output logic [31:0] o_core_rdata  ,   // valid one cycle after the read request
    // Per-device read/write enables
    output logic        o_dmem_rden   ,
    output logic        o_dmem_wren   ,
    output logic        o_led_rden    ,
    output logic        o_led_wren    ,
    output logic        o_hex_rden    ,
    output logic        o_hex_wren    ,
    output logic        o_sw_rden     ,
    output logic        o_key_rden    ,
    output logic        o_timer_rden  ,
    output logic        o_timer_wren  ,
    output logic        o_gpio_rden   ,
    output logic        o_gpio_wren   ,
    output logic        o_test_wren   ,
    // Per-device read data
    input  logic [31:0] i_dmem_rdata  ,
    input  logic [31:0] i_led_rdata   ,
    input  logic [31:0] i_hex_rdata   ,
    input  logic [31:0] i_sw_rdata    ,
    input  logic [31:0] i_key_rdata   ,
    input  logic [31:0] i_timer_rdata ,
    input  logic [31:0] i_gpio_rdata
);

  logic io_page;
  logic sel_dmem, sel_led, sel_hex, sel_sw, sel_key, sel_timer, sel_gpio, sel_test;
  logic [6:0] sel_vec, sel_q;

  assign io_page   = (i_core_addr[31:16] == 16'h4000);
  assign sel_led   = io_page & (i_core_addr[15:12] == 4'h0);
  assign sel_hex   = io_page & (i_core_addr[15:12] == 4'h1);
  assign sel_sw    = io_page & (i_core_addr[15:12] == 4'h2);
  assign sel_key   = io_page & (i_core_addr[15:12] == 4'h3);
  assign sel_timer = io_page & (i_core_addr[15:12] == 4'h4);
  assign sel_gpio  = io_page & (i_core_addr[15:12] == 4'h5);
  assign sel_test  = io_page & (i_core_addr[15:12] == 4'hF);
  assign sel_dmem  = (i_core_addr[31:16] == 16'h8400) & (i_core_addr[15:14] == 2'b00);

  assign o_dmem_rden  = i_core_rden & sel_dmem;
  assign o_led_rden   = i_core_rden & sel_led;
  assign o_hex_rden   = i_core_rden & sel_hex;
  assign o_sw_rden    = i_core_rden & sel_sw;
  assign o_key_rden   = i_core_rden & sel_key;
  assign o_timer_rden = i_core_rden & sel_timer;
  assign o_gpio_rden  = i_core_rden & sel_gpio;

  assign o_dmem_wren  = i_core_wren & sel_dmem;
  assign o_led_wren   = i_core_wren & sel_led;
  assign o_hex_wren   = i_core_wren & sel_hex;
  assign o_timer_wren = i_core_wren & sel_timer;
  assign o_gpio_wren  = i_core_wren & sel_gpio;
  assign o_test_wren  = i_core_wren & sel_test;

  // Reserved, testbench-device and unmapped reads select nothing and therefore return 0.
  assign sel_vec = {sel_gpio, sel_timer, sel_key, sel_sw, sel_hex, sel_led, sel_dmem};

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn)          sel_q <= 7'd0;
    else if (i_core_rden) sel_q <= sel_vec;
  end

  assign o_core_rdata = ({32{sel_q[0]}} & i_dmem_rdata)
                      | ({32{sel_q[1]}} & i_led_rdata)
                      | ({32{sel_q[2]}} & i_hex_rdata)
                      | ({32{sel_q[3]}} & i_sw_rdata)
                      | ({32{sel_q[4]}} & i_key_rdata)
                      | ({32{sel_q[5]}} & i_timer_rdata)
                      | ({32{sel_q[6]}} & i_gpio_rdata);

endmodule
