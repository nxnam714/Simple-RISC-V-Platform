// Data memory: synchronous read and write.
//   write : at the rising edge that ends a cycle with i_wren = 1 (per-byte mask i_bmsk)
//   read  : when i_rden = 1 the addressed word is returned on o_rdata one cycle later;
//           o_rdata holds its value while i_rden is low.
// Four byte-wide arrays let synthesis infer a byte-enabled block RAM.
module dmem #(
    parameter logic [31:0] START_ADDR = 32'h8400_0000,
    parameter int unsigned ADDR_WIDTH = 14
) (
    input  logic        i_clk   ,
    input  logic [31:0] i_addr  ,
    input  logic [31:0] i_wdata ,
    input  logic [ 3:0] i_bmsk  ,
    input  logic        i_rden  ,
    input  logic        i_wren  ,
    output logic [31:0] o_rdata
);

  logic [7:0] mem0 [2**(ADDR_WIDTH-2)];
  logic [7:0] mem1 [2**(ADDR_WIDTH-2)];
  logic [7:0] mem2 [2**(ADDR_WIDTH-2)];
  logic [7:0] mem3 [2**(ADDR_WIDTH-2)];

  logic [ADDR_WIDTH-1:2] word_index;
  assign word_index = i_addr[ADDR_WIDTH-1:2];

  always_ff @(posedge i_clk) begin
    if (i_wren & i_bmsk[0]) mem0[word_index] <= i_wdata[7:0];
    if (i_wren & i_bmsk[1]) mem1[word_index] <= i_wdata[15:8];
    if (i_wren & i_bmsk[2]) mem2[word_index] <= i_wdata[23:16];
    if (i_wren & i_bmsk[3]) mem3[word_index] <= i_wdata[31:24];
  end

  always_ff @(posedge i_clk) begin
    if (i_rden) o_rdata <= {mem3[word_index], mem2[word_index], mem1[word_index], mem0[word_index]};
  end

  logic unused_ok;
  assign unused_ok = &{1'b0, START_ADDR};

endmodule
