// Branch Resolution Unit (EX stage): evaluates the branch condition, detects a
// misprediction, provides the redirect PC and the predictor update.
//   i_prd_taken : direction predicted at fetch (BTB hit and counter says taken)
//   i_prd_hit   : BTB hit at fetch
//   i_prd_count : predictor counter read at fetch   i_prd_index : predictor index used
// Indirect jumps (jalr) are never predicted nor recorded: always a "not-taken" misprediction.
module bru #(
  parameter int unsigned N = 8
) (
  input  logic [3:0]   i_bru_op,
  input  logic [31:0]  i_rs1_data,
  input  logic [31:0]  i_rs2_data,
  input  logic [31:0]  i_pc,
  input  logic [31:0]  i_pc4,
  input  logic [31:0]  i_alu_data,
  input  logic         i_prd_taken,
  input  logic         i_prd_hit,
  input  logic [ 1:0]  i_prd_count,
  input  logic [N-1:0] i_prd_index,
  output logic         o_is_ctrl,
  output logic         o_is_jump,
  output logic         o_taken,
  output logic         o_mispredict,
  output logic [31:0]  o_redirect_pc,
  output logic [31:0]  o_upd_pc,
  output logic [N-1:0] o_upd_index,
  output logic [31:0]  o_upd_btb,
  output logic         o_upd_jal,
  output logic [ 1:0]  o_upd_bht,
  output logic         o_upd_valid,
  output logic         o_upd_cond
);

  logic br_eq, br_lt, br_unsigned, cond_taken;
  logic [1:0] base;

  assign br_unsigned = (i_bru_op == 4'd5) | (i_bru_op == 4'd6);

  brc u_brc (
    .i_rs1_data    (i_rs1_data),
    .i_rs2_data    (i_rs2_data),
    .i_br_unsigned (br_unsigned),
    .o_br_equal    (br_eq),
    .o_br_less     (br_lt)
  );

  always_comb begin
    case (i_bru_op)
      4'd1:    cond_taken = br_eq;
      4'd2:    cond_taken = ~br_eq;
      4'd3,
      4'd5:    cond_taken = br_lt;
      4'd4,
      4'd6:    cond_taken = ~br_lt;
      default: cond_taken = 1'b0;
    endcase
  end

  assign o_is_ctrl = (i_bru_op != 4'd0);
  assign o_is_jump = (i_bru_op == 4'd7) | (i_bru_op == 4'd8);
  assign o_taken   = o_is_jump | cond_taken;

  // Table 9: direction mismatch is a misprediction.
  assign o_mispredict  = o_is_ctrl & (o_taken ^ i_prd_taken);
  assign o_redirect_pc = o_taken ? {i_alu_data[31:1], 1'b0} : i_pc4;

  // Predictor update (branches and direct jumps only).
  assign o_upd_valid = o_is_ctrl & (i_bru_op != 4'd8);
  assign o_upd_cond  = o_upd_valid & (i_bru_op != 4'd7);
  assign o_upd_jal   = (i_bru_op == 4'd7);
  assign o_upd_pc    = i_pc;
  assign o_upd_index = i_prd_index;
  assign o_upd_btb   = {i_alu_data[31:1], 1'b0};

  // A first encounter (BTB miss) starts from the weakly-not-taken state 01.
  assign base = i_prd_hit ? i_prd_count : 2'b01;

  always_comb begin
    case ({o_taken, base})
      3'b0_00: o_upd_bht = 2'b00;
      3'b0_01: o_upd_bht = 2'b00;
      3'b0_10: o_upd_bht = 2'b01;
      3'b0_11: o_upd_bht = 2'b10;
      3'b1_00: o_upd_bht = 2'b01;
      3'b1_01: o_upd_bht = 2'b10;
      3'b1_10: o_upd_bht = 2'b11;
      default: o_upd_bht = 2'b11;
    endcase
  end

endmodule : bru
