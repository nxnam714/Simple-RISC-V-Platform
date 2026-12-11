module dmem #(
    parameter logic [31:0] START_ADDR = 32'h8008_0000,
    parameter int unsigned ADDR_WIDTH = 16
) (
    input  logic        i_clk   ,
    input  logic [31:0] i_addr  ,
    input  logic [31:0] i_wdata ,
    input  logic [ 3:0] i_bmsk  ,
    input  logic        i_wren  ,
    output logic [31:0] o_rdata
);

// Insert your code here.
  logic [ADDR_WIDTH-1:2] word_index;
  assign word_index = i_addr[ADDR_WIDTH-1:2];

`ifdef ALTERA_PROJECT
  // Four byte-wide single-port synchronous RAM banks guarantee M10K block-RAM
  // inference in Quartus (matches Milestone 4).
  (* ramstyle = "M10K, no_rw_check" *) logic [7:0] mem0 [0:2**(ADDR_WIDTH-2)-1];
  (* ramstyle = "M10K, no_rw_check" *) logic [7:0] mem1 [0:2**(ADDR_WIDTH-2)-1];
  (* ramstyle = "M10K, no_rw_check" *) logic [7:0] mem2 [0:2**(ADDR_WIDTH-2)-1];
  (* ramstyle = "M10K, no_rw_check" *) logic [7:0] mem3 [0:2**(ADDR_WIDTH-2)-1];

  logic [7:0] rdata0, rdata1, rdata2, rdata3;

  always_ff @(posedge i_clk) begin
    if (i_wren & i_bmsk[0]) mem0[word_index] <= i_wdata[7:0];
    rdata0 <= mem0[word_index];
  end

  always_ff @(posedge i_clk) begin
    if (i_wren & i_bmsk[1]) mem1[word_index] <= i_wdata[15:8];
    rdata1 <= mem1[word_index];
  end

  always_ff @(posedge i_clk) begin
    if (i_wren & i_bmsk[2]) mem2[word_index] <= i_wdata[23:16];
    rdata2 <= mem2[word_index];
  end

  always_ff @(posedge i_clk) begin
    if (i_wren & i_bmsk[3]) mem3[word_index] <= i_wdata[31:24];
    rdata3 <= mem3[word_index];
  end

  assign o_rdata = {rdata3, rdata2, rdata1, rdata0};
`else
  logic [7:0] mem [2**ADDR_WIDTH];

  always_ff @(posedge i_clk) begin
    if (i_wren) begin
      if (i_bmsk[0]) mem[{word_index, 2'b00}] <= i_wdata[7:0];
      if (i_bmsk[1]) mem[{word_index, 2'b01}] <= i_wdata[15:8];
      if (i_bmsk[2]) mem[{word_index, 2'b10}] <= i_wdata[23:16];
      if (i_bmsk[3]) mem[{word_index, 2'b11}] <= i_wdata[31:24];
    end
  end

  assign o_rdata = {mem[{word_index, 2'b11}],
                    mem[{word_index, 2'b10}],
                    mem[{word_index, 2'b01}],
                    mem[{word_index, 2'b00}]};
`endif

  logic unused_ok;
  assign unused_ok = &{1'b0, START_ADDR, i_addr[31:ADDR_WIDTH], i_addr[1:0]};

endmodule

