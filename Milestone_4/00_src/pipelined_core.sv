// 5-stage pipelined RV32I core: IF - ID - EX - MEM - WB.
//
//  IF  : PC register; IMEM, BTB and BHT/PHT are addressed with next_pc and read
//        synchronously, so the instruction and prediction for `pc` are ready in this cycle.
//  ID  : decode, register read (with WB->ID bypass when forwarding), hazard detection.
//  EX  : ALU, forwarding muxes, branch resolution (BRU), flush on misprediction.
//  MEM : load/store request to the bus (read data returns one cycle later).
//  WB  : load data select/align/extend, register write, debug (retirement) outputs.
//
// Configuration (parameters):
//   FWD_EN : 0 stall-only data hazards, 1 stall + forwarding
//   PRED   : 0 none (PC+4), 1 static taken (BTB), 2 bimodal, 3 G-share
//
// Flush is always synchronous: a mispredict makes IF/ID and ID/EX load bubbles.
module pipelined_core #(
  parameter int unsigned FWD_EN = 1,
  parameter int unsigned PRED   = 3,
  parameter int unsigned BTB_N  = 6,
  parameter int unsigned BHT_M  = 8
) (
  input  logic        i_clk,
  input  logic        i_rstn,
  // Instruction memory (synchronous read)
  output logic        o_imem_rden,
  output logic [31:0] o_imem_addr,
  input  logic [31:0] i_imem_rdata,
  // Data bus (MEM stage request, read data one cycle later)
  output logic [31:0] o_dmem_addr,
  output logic [31:0] o_dmem_wdata,
  output logic [ 3:0] o_dmem_bmsk,
  output logic        o_dmem_rden,
  output logic        o_dmem_wren,
  input  logic [31:0] i_dmem_rdata,
  // Debug (instruction in WB)
  output logic        o_db_valid,
  output logic        o_db_branch,
  output logic        o_db_mispred
);

  // The PC resets to BASE-4 and the first IF cycle is an invalid slot; the cycle after,
  // pc = BASE and the memories already hold the first instruction.
  localparam logic [31:0] PC_RESET = 32'h7FFF_FFFC;

  // ===========================================================================
  // Signals
  // ===========================================================================
  // IF
  logic [31:0] pc, pc4_if, next_pc;
  logic        if_vld;
  logic        p_taken, p_hit;
  logic [31:0] p_target;
  logic [ 1:0] p_count;
  logic [BHT_M-1:0] p_index;
  logic        pc4_cout;

  // IF/ID
  logic        id_vld;
  logic [31:0] id_pc, id_pc4, id_instr;
  logic        id_pred_taken, id_pred_hit;
  logic [ 1:0] id_pred_count;
  logic [BHT_M-1:0] id_pred_index;

  // ID decode
  logic        d_valid, d_rs1_used, d_rs2_used, d_rd_wren, d_mem_rden, d_mem_wren;
  logic [2:0]  d_imm_sel;
  logic [1:0]  d_opa_sel;
  logic        d_opb_sel;
  logic [3:0]  d_alu_op, d_bru_op;
  logic [4:0]  id_rs1, id_rs2, id_rd;
  logic [31:0] rf_rs1, rf_rs2, id_rs1_data, id_rs2_data, id_imm;
  logic        stall, flush, id_issue;

  // ID/EX
  logic        ex_vld, ex_rd_wren, ex_mem_rden, ex_mem_wren, ex_opb_sel;
  logic [31:0] ex_pc, ex_pc4, ex_rs1_data, ex_rs2_data, ex_imm;
  logic [4:0]  ex_rs1, ex_rs2, ex_rd;
  logic [1:0]  ex_opa_sel;
  logic [3:0]  ex_alu_op, ex_bru_op;
  logic [2:0]  ex_f3;
  logic        ex_pred_taken, ex_pred_hit;
  logic [ 1:0] ex_pred_count;
  logic [BHT_M-1:0] ex_pred_index;

  // EX
  logic [31:0] fwd_rs1, fwd_rs2, op_a, op_b, alu_data, ex_result;
  logic        b_is_ctrl, b_is_jump, b_taken, b_mispredict;
  logic [31:0] b_redirect_pc, b_upd_pc, b_upd_btb;
  logic [BHT_M-1:0] b_upd_index;
  logic        b_upd_jal, b_upd_valid, b_upd_cond;
  logic [ 1:0] b_upd_bht;

  // EX/MEM
  logic        mem_vld, mem_rd_wren, mem_rden, mem_wren, mem_is_ctrl, mem_mispred;
  logic [31:0] mem_addr, mem_result, mem_st_data;
  logic [4:0]  mem_rd;
  logic [2:0]  mem_f3;

  // MEM/WB
  logic        wb_vld, wb_rd_wren, wb_is_load, wb_is_ctrl, wb_mispred;
  logic [31:0] wb_result;
  logic [4:0]  wb_rd;
  logic [2:0]  wb_f3;
  logic [1:0]  wb_addr_lo;
  logic [31:0] wb_ld_data, wb_data;

  // ===========================================================================
  // IF stage
  // ===========================================================================
  adder u_pc4 (
    .i_a        (pc),
    .i_b        (32'd4),
    .i_sub      (1'b0),
    .i_unsigned (1'b1),
    .o_sum      (pc4_if),
    .o_cout     (pc4_cout)
  );

  // Priority: misprediction > stall (hold) > predicted-taken target > PC+4.
  always_comb begin
    if      (flush)                 next_pc = b_redirect_pc;
    else if (stall)                 next_pc = pc;
    else if (if_vld & p_taken)      next_pc = p_target;
    else                            next_pc = pc4_if;
  end

  // While stalled, the memories are not read so the fetched instruction/prediction holds.
  assign o_imem_rden = flush | ~stall;
  assign o_imem_addr = next_pc;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      pc     <= PC_RESET;
      if_vld <= 1'b0;
    end
    else begin
      pc     <= next_pc;
      if_vld <= 1'b1;
    end
  end

  predictor #(
    .PRED  (PRED ),
    .BTB_N (BTB_N),
    .BHT_M (BHT_M)
  ) u_pred (
    .i_clk       (i_clk        ),
    .i_rstn      (i_rstn       ),
    .i_rden      (o_imem_rden  ),
    .i_pc        (pc           ),
    .i_next_pc   (next_pc      ),
    .o_taken     (p_taken      ),
    .o_target    (p_target     ),
    .o_hit       (p_hit        ),
    .o_count     (p_count      ),
    .o_index     (p_index      ),
    .i_upd_valid (b_upd_valid & ex_vld),
    .i_upd_pc    (b_upd_pc     ),
    .i_upd_btb   (b_upd_btb    ),
    .i_upd_jal   (b_upd_jal    ),
    .i_upd_index (b_upd_index  ),
    .i_upd_bht   (b_upd_bht    ),
    .i_upd_cond  (b_upd_cond & ex_vld),
    .i_upd_taken (b_taken      )
  );

  // ===========================================================================
  // IF/ID register
  // ===========================================================================
  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      id_vld <= 1'b0;
    end
    else if (flush) begin
      id_vld <= 1'b0;                          // wrong-path instruction becomes a bubble
    end
    else if (!stall) begin
      id_vld <= if_vld;
    end
  end

  always_ff @(posedge i_clk) begin
    if (!stall) begin
      id_pc         <= pc;
      id_pc4        <= pc4_if;
      id_instr      <= i_imem_rdata;
      id_pred_taken <= if_vld & p_taken;
      id_pred_hit   <= if_vld & p_hit;
      id_pred_count <= p_count;
      id_pred_index <= p_index;
    end
  end

  // ===========================================================================
  // ID stage
  // ===========================================================================
  assign id_rs1 = id_instr[19:15];
  assign id_rs2 = id_instr[24:20];
  assign id_rd  = id_instr[11:7];

  decoder u_dec (
    .i_instr    (id_instr  ),
    .o_valid    (d_valid   ),
    .o_rs1_used (d_rs1_used),
    .o_rs2_used (d_rs2_used),
    .o_rd_wren  (d_rd_wren ),
    .o_imm_sel  (d_imm_sel ),
    .o_opa_sel  (d_opa_sel ),
    .o_opb_sel  (d_opb_sel ),
    .o_alu_op   (d_alu_op  ),
    .o_bru_op   (d_bru_op  ),
    .o_mem_rden (d_mem_rden),
    .o_mem_wren (d_mem_wren)
  );

  immgen u_imm (
    .i_instr   (id_instr),
    .i_imm_sel (d_imm_sel),
    .o_imm     (id_imm)
  );

  regfile u_rf (
    .i_clk      (i_clk     ),
    .i_rstn     (i_rstn    ),
    .i_rs1_addr (id_rs1    ),
    .i_rs2_addr (id_rs2    ),
    .i_rd_addr  (wb_rd     ),
    .i_rd_data  (wb_data   ),
    .i_rd_wren  (wb_rd_wren),
    .o_rs1_data (rf_rs1    ),
    .o_rs2_data (rf_rs2    )
  );

  // ---- Hazard detection ----------------------------------------------------
  logic use1, use2, hz_rs1, hz_rs2;
  assign use1 = id_vld & d_rs1_used & (id_rs1 != 5'd0);
  assign use2 = id_vld & d_rs2_used & (id_rs2 != 5'd0);

  generate
    if (FWD_EN != 0) begin : g_hz_fwd
      // Only the load-use case remains: the loaded data is not available to EX before WB.
      logic ld_ex;
      assign ld_ex  = ex_vld & ex_mem_rden & ex_rd_wren;
      assign hz_rs1 = use1 & ld_ex & (ex_rd == id_rs1);
      assign hz_rs2 = use2 & ld_ex & (ex_rd == id_rs2);
      // WB -> ID bypass inside the decode stage.
      assign id_rs1_data = (wb_rd_wren & (wb_rd == id_rs1) & (id_rs1 != 5'd0)) ? wb_data : rf_rs1;
      assign id_rs2_data = (wb_rd_wren & (wb_rd == id_rs2) & (id_rs2 != 5'd0)) ? wb_data : rf_rs2;
    end
    else begin : g_hz_stall
      // No forwarding: wait until the producer has written the register file.
      assign hz_rs1 = use1 & ((ex_vld  & ex_rd_wren  & (ex_rd  == id_rs1)) |
                              (mem_vld & mem_rd_wren & (mem_rd == id_rs1)) |
                              (wb_vld  & wb_rd_wren  & (wb_rd  == id_rs1)));
      assign hz_rs2 = use2 & ((ex_vld  & ex_rd_wren  & (ex_rd  == id_rs2)) |
                              (mem_vld & mem_rd_wren & (mem_rd == id_rs2)) |
                              (wb_vld  & wb_rd_wren  & (wb_rd  == id_rs2)));
      assign id_rs1_data = rf_rs1;
      assign id_rs2_data = rf_rs2;
    end
  endgenerate

  assign stall    = hz_rs1 | hz_rs2;
  assign flush    = ex_vld & b_mispredict;
  // Illegal instructions and wrong-path/stalled slots issue a bubble.
  assign id_issue = id_vld & d_valid & ~stall & ~flush;

  // ===========================================================================
  // ID/EX register
  // ===========================================================================
  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      ex_vld      <= 1'b0;
      ex_rd_wren  <= 1'b0;
      ex_mem_rden <= 1'b0;
      ex_mem_wren <= 1'b0;
      ex_bru_op   <= 4'd0;
    end
    else begin
      ex_vld      <= id_issue;
      ex_rd_wren  <= id_issue & d_rd_wren;
      ex_mem_rden <= id_issue & d_mem_rden;
      ex_mem_wren <= id_issue & d_mem_wren;
      ex_bru_op   <= id_issue ? d_bru_op : 4'd0;
    end
  end

  always_ff @(posedge i_clk) begin
    ex_pc         <= id_pc;
    ex_pc4        <= id_pc4;
    ex_rs1_data   <= id_rs1_data;
    ex_rs2_data   <= id_rs2_data;
    ex_imm        <= id_imm;
    ex_rs1        <= id_rs1;
    ex_rs2        <= id_rs2;
    ex_rd         <= id_rd;
    ex_opa_sel    <= d_opa_sel;
    ex_opb_sel    <= d_opb_sel;
    ex_alu_op     <= d_alu_op;
    ex_f3         <= id_instr[14:12];
    ex_pred_taken <= id_pred_taken;
    ex_pred_hit   <= id_pred_hit;
    ex_pred_count <= id_pred_count;
    ex_pred_index <= id_pred_index;
  end

  // ===========================================================================
  // EX stage
  // ===========================================================================
  // Forwarding: EX/MEM result has priority over the (older) WB result.
  generate
    if (FWD_EN != 0) begin : g_fwd
      always_comb begin
        if      (mem_vld & mem_rd_wren & (mem_rd == ex_rs1) & (ex_rs1 != 5'd0)) fwd_rs1 = mem_result;
        else if (wb_vld  & wb_rd_wren  & (wb_rd  == ex_rs1) & (ex_rs1 != 5'd0)) fwd_rs1 = wb_data;
        else                                                                    fwd_rs1 = ex_rs1_data;

        if      (mem_vld & mem_rd_wren & (mem_rd == ex_rs2) & (ex_rs2 != 5'd0)) fwd_rs2 = mem_result;
        else if (wb_vld  & wb_rd_wren  & (wb_rd  == ex_rs2) & (ex_rs2 != 5'd0)) fwd_rs2 = wb_data;
        else                                                                    fwd_rs2 = ex_rs2_data;
      end
    end
    else begin : g_nofwd
      assign fwd_rs1 = ex_rs1_data;
      assign fwd_rs2 = ex_rs2_data;
    end
  endgenerate

  always_comb begin
    case (ex_opa_sel)
      2'd0:    op_a = fwd_rs1;
      2'd1:    op_a = ex_pc;
      default: op_a = 32'd0;
    endcase
  end
  assign op_b = ex_opb_sel ? ex_imm : fwd_rs2;

  alu u_alu (
    .i_op_a     (op_a),
    .i_op_b     (op_b),
    .i_alu_op   (ex_alu_op),
    .o_alu_data (alu_data)
  );

  bru #(.N(BHT_M)) u_bru (
    .i_bru_op      (ex_bru_op    ),
    .i_rs1_data    (fwd_rs1      ),
    .i_rs2_data    (fwd_rs2      ),
    .i_pc          (ex_pc        ),
    .i_pc4         (ex_pc4       ),
    .i_alu_data    (alu_data     ),
    .i_prd_taken   (ex_pred_taken),
    .i_prd_hit     (ex_pred_hit  ),
    .i_prd_count   (ex_pred_count),
    .i_prd_index   (ex_pred_index),
    .o_is_ctrl     (b_is_ctrl    ),
    .o_is_jump     (b_is_jump    ),
    .o_taken       (b_taken      ),
    .o_mispredict  (b_mispredict ),
    .o_redirect_pc (b_redirect_pc),
    .o_upd_pc      (b_upd_pc     ),
    .o_upd_index   (b_upd_index  ),
    .o_upd_btb     (b_upd_btb    ),
    .o_upd_jal     (b_upd_jal    ),
    .o_upd_bht     (b_upd_bht    ),
    .o_upd_valid   (b_upd_valid  ),
    .o_upd_cond    (b_upd_cond   )
  );

  // Value that will be written to rd: PC+4 for jal/jalr, else the ALU result.
  assign ex_result = b_is_jump ? ex_pc4 : alu_data;

  // ===========================================================================
  // EX/MEM register
  // ===========================================================================
  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      mem_vld     <= 1'b0;
      mem_rd_wren <= 1'b0;
      mem_rden    <= 1'b0;
      mem_wren    <= 1'b0;
      mem_is_ctrl <= 1'b0;
      mem_mispred <= 1'b0;
    end
    else begin
      mem_vld     <= ex_vld;
      mem_rd_wren <= ex_vld & ex_rd_wren;
      mem_rden    <= ex_vld & ex_mem_rden;
      mem_wren    <= ex_vld & ex_mem_wren;
      mem_is_ctrl <= ex_vld & b_is_ctrl;
      mem_mispred <= ex_vld & b_mispredict;
    end
  end

  always_ff @(posedge i_clk) begin
    mem_addr    <= alu_data;
    mem_result  <= ex_result;
    mem_st_data <= fwd_rs2;
    mem_rd      <= ex_rd;
    mem_f3      <= ex_f3;
  end

  // ===========================================================================
  // MEM stage: request to the bus; loads return data in the next cycle (WB)
  // ===========================================================================
  assign o_dmem_addr = mem_addr;
  assign o_dmem_rden = mem_rden;
  assign o_dmem_wren = mem_wren;

  lsu_st u_lsu_st (
    .i_addr_lo (mem_addr[1:0]),
    .i_st_data (mem_st_data  ),
    .i_funct3  (mem_f3       ),
    .i_wren    (mem_wren     ),
    .o_wdata   (o_dmem_wdata ),
    .o_bmsk    (o_dmem_bmsk  )
  );

  // ===========================================================================
  // MEM/WB register
  // ===========================================================================
  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      wb_vld     <= 1'b0;
      wb_rd_wren <= 1'b0;
      wb_is_load <= 1'b0;
      wb_is_ctrl <= 1'b0;
      wb_mispred <= 1'b0;
    end
    else begin
      wb_vld     <= mem_vld;
      wb_rd_wren <= mem_vld & mem_rd_wren;
      wb_is_load <= mem_vld & mem_rden;
      wb_is_ctrl <= mem_vld & mem_is_ctrl;
      wb_mispred <= mem_vld & mem_mispred;
    end
  end

  always_ff @(posedge i_clk) begin
    wb_result  <= mem_result;
    wb_rd      <= mem_rd;
    wb_f3      <= mem_f3;
    wb_addr_lo <= mem_addr[1:0];
  end

  // ===========================================================================
  // WB stage
  // ===========================================================================
  lsu_ld u_lsu_ld (
    .i_addr_lo (wb_addr_lo ),
    .i_funct3  (wb_f3      ),
    .i_rdata   (i_dmem_rdata),
    .o_ld_data (wb_ld_data )
  );

  assign wb_data = wb_is_load ? wb_ld_data : wb_result;

  // Debug outputs describe the instruction retiring in WB (zero for bubbles).
  assign o_db_valid   = wb_vld;
  assign o_db_branch  = wb_vld & wb_is_ctrl;
  assign o_db_mispred = wb_vld & wb_mispred;

  logic unused_ok;
  assign unused_ok = &{1'b0, pc4_cout, ex_rs1[0]};

endmodule : pipelined_core
