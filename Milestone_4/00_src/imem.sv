// Instruction memory: synchronous read with read enable.
// When i_rden is high, i_addr is sampled at the rising clock edge and the instruction is
// available on o_data one cycle later. While i_rden is low, o_data holds its last value.
`ifndef FPGA_APP
    `define FPGA_APP 1
`endif

module imem #(
    parameter logic [31:0] START_ADDR  = 32'h8000_0000,
    parameter int unsigned ADDR_WIDTH  = 19,
    parameter string       PROGRAMFILE = ""
) (
    input  logic        i_clk  ,
    input  logic        i_rden ,
    input  logic [31:0] i_addr ,
    output logic [31:0] o_data
);

`ifdef ALTERA_PROJECT
  // FPGA: word array with synchronous read and read enable -> inferred M10K/M4K block ROM.
  localparam int unsigned N_WORDS = (2 ** ADDR_WIDTH) / 4;
  (* ramstyle = "M10K" *) logic [31:0] mem [0:N_WORDS-1];

  initial begin
    if (`FPGA_APP == 2)
      $readmemh("../../../02_test/c_program/int_sqrt/build/int_sqrt_4b.hex", mem);
    else
      $readmemh("../../../02_test/c_program/factorial_fibonacci/build/factorial_fibonacci_4b.hex", mem);
  end

  always_ff @(posedge i_clk) begin
    if (i_rden) o_data <= mem[i_addr[ADDR_WIDTH-1:2]];
  end
`elsif IMEM_4B
  localparam int unsigned N_WORDS = (2 ** ADDR_WIDTH) / 4;
  logic [31:0] mem [0:N_WORDS-1];

  initial begin
    if (PROGRAMFILE != "") $readmemh(PROGRAMFILE, mem);
  end

  always_ff @(posedge i_clk) begin
    if (i_rden) o_data <= mem[i_addr[ADDR_WIDTH-1:2]];
  end
`else
  logic [7:0] mem [0:2**ADDR_WIDTH-1];
  logic [ADDR_WIDTH-1:2] word_index;
  assign word_index = i_addr[ADDR_WIDTH-1:2];

  initial begin
    if (PROGRAMFILE != "") $readmemh(PROGRAMFILE, mem);
  end

  always_ff @(posedge i_clk) begin
    if (i_rden) o_data <= {mem[{word_index, 2'b11}],
                           mem[{word_index, 2'b10}],
                           mem[{word_index, 2'b01}],
                           mem[{word_index, 2'b00}]};
  end
`endif

  logic unused_ok;
  assign unused_ok = &{1'b0, START_ADDR, i_addr[31:ADDR_WIDTH], i_addr[1:0]};

endmodule
