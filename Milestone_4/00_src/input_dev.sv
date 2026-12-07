// Read-only input device (SW at 0x4000_2000, KEY at 0x4000_3000), synchronous read.
//   +0x0: returns i_value sampled when i_rden is high; other offsets read 0.
//   Writes are ignored (no storage at all). The read data is held while i_rden is low.
module input_dev (
    input  logic        i_clk   ,
    input  logic        i_rstn  ,
    input  logic [11:0] i_addr  ,
    input  logic        i_rden  ,
    input  logic [31:0] i_value ,
    output logic [31:0] o_rdata
);

  logic sel;
  assign sel = (i_addr[11:2] == 10'h000);

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn)     o_rdata <= 32'd0;
    else if (i_rden) o_rdata <= {32{sel}} & i_value;
  end

endmodule
