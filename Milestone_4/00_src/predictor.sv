// Branch predictor (fetch side).  PRED selects the scheme:
//   0 none (always PC+4)      1 static: predict taken on any BTB hit
//   2 bimodal (2-bit BHT)     3 G-share (2-bit PHT indexed by PC xor global history)
// BTB : 2**BTB_N entries, tag = PC[31:BTB_N+2], target, "jal" flag, valid bit
// BHT / PHT : 2**BHT_M two-bit saturating counters, reset/initialized to 01 (weakly not taken)
// The BTB and BHT/PHT are synchronous memories addressed with next_pc (and read enabled
// together with the IMEM), so the prediction is ready in the cycle the instruction is fetched.
module predictor #(
  parameter int unsigned PRED  = 3,
  parameter int unsigned BTB_N = 6,
  parameter int unsigned BHT_M = 8
) (
  input  logic              i_clk,
  input  logic              i_rstn,
  // Fetch interface
  input  logic              i_rden,         // same enable as IMEM
  input  logic [31:0]       i_pc,           // PC of the instruction being fetched
  input  logic [31:0]       i_next_pc,      // address presented to the memories
  output logic              o_taken,
  output logic [31:0]       o_target,
  output logic              o_hit,
  output logic [1:0]        o_count,
  output logic [BHT_M-1:0]  o_index,
  // Update interface (from EX / BRU)
  input  logic              i_upd_valid,
  input  logic [31:0]       i_upd_pc,
  input  logic [31:0]       i_upd_btb,
  input  logic              i_upd_jal,
  input  logic [BHT_M-1:0]  i_upd_index,
  input  logic [1:0]        i_upd_bht,
  input  logic              i_upd_cond,
  input  logic              i_upd_taken
);

  localparam int unsigned TAG_W = 30 - BTB_N;

  generate
    if (PRED == 0) begin : g_none
      assign o_taken  = 1'b0;
      assign o_target = 32'd0;
      assign o_hit    = 1'b0;
      assign o_count  = 2'b01;
      assign o_index  = '0;

      logic unused_ok;
      assign unused_ok = &{1'b0, i_clk, i_rstn, i_rden, i_pc, i_next_pc, i_upd_valid, i_upd_pc,
                           i_upd_btb, i_upd_jal, i_upd_index, i_upd_bht, i_upd_cond, i_upd_taken};
    end
    else begin : g_pred
      // ---------------- BTB ----------------
      (* ramstyle = "M10K, no_rw_check" *) logic [TAG_W+30:0] btb_mem [0:2**BTB_N-1]; // {jal, tag, target[31:2]}
      logic [2**BTB_N-1:0] btb_valid;
      logic [TAG_W+30:0]   btb_q;
      logic                valid_q;
      logic [BTB_N-1:0]    btb_rd_idx, btb_wr_idx;

      assign btb_rd_idx = i_next_pc[BTB_N+1:2];
      assign btb_wr_idx = i_upd_pc[BTB_N+1:2];

      always_ff @(posedge i_clk) begin
        if (i_upd_valid) btb_mem[btb_wr_idx] <= {i_upd_jal, i_upd_pc[31:BTB_N+2], i_upd_btb[31:2]};
        if (i_rden)      btb_q               <= btb_mem[btb_rd_idx];
      end

      always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
          btb_valid <= '0;
          valid_q   <= 1'b0;
        end
        else begin
          if (i_upd_valid) btb_valid[btb_wr_idx] <= 1'b1;
          if (i_rden)      valid_q <= btb_valid[btb_rd_idx];
        end
      end

      logic              q_jal;
      logic [TAG_W-1:0]  q_tag;
      logic [29:0]       q_tgt;
      assign {q_jal, q_tag, q_tgt} = btb_q;

      assign o_hit    = valid_q & (q_tag == i_pc[31:BTB_N+2]) & (i_pc[1:0] == 2'b00);
      assign o_target = {q_tgt, 2'b00};

      if (PRED == 1) begin : g_static
        assign o_taken = o_hit;
        assign o_count = 2'b01;
        assign o_index = '0;

        logic unused_ok;
        assign unused_ok = &{1'b0, q_jal, i_pc[BTB_N+1:2], i_next_pc[31:BTB_N+2], i_next_pc[1:0],
                             i_upd_pc[1:0], i_upd_btb[1:0], i_upd_index, i_upd_bht, i_upd_cond, i_upd_taken};
      end
      else begin : g_dyn
        // ---------------- BHT (bimodal) / PHT (G-share) ----------------
        (* ramstyle = "M10K, no_rw_check" *) logic [1:0] cnt_mem [0:2**BHT_M-1];
        logic [1:0]        cnt_q;
        logic [BHT_M-1:0]  idx_next, idx_q, ghr;

        initial begin
          for (int i = 0; i != 2**BHT_M; i++) cnt_mem[i] = 2'b01;
        end

        if (PRED == 2) begin : g_bimodal
          assign idx_next = i_next_pc[BHT_M+1:2];
          assign ghr      = '0;
        end
        else begin : g_gshare
          // Global history of committed conditional-branch outcomes (updated in EX).
          logic [BHT_M-1:0] ghr_q, ghr_next;
          assign ghr_next = i_upd_cond ? {ghr_q[BHT_M-2:0], i_upd_taken} : ghr_q;

          always_ff @(posedge i_clk or negedge i_rstn) begin
            if (!i_rstn) ghr_q <= '0;
            else         ghr_q <= ghr_next;
          end

          assign ghr      = ghr_q;
          assign idx_next = i_next_pc[BHT_M+1:2] ^ ghr_next;
        end

        always_ff @(posedge i_clk) begin
          if (i_upd_valid) cnt_mem[i_upd_index] <= i_upd_bht;
          if (i_rden) begin
            cnt_q <= cnt_mem[idx_next];
            idx_q <= idx_next;
          end
        end

        assign o_count = cnt_q;
        assign o_index = idx_q;
        // A jal is always taken, so a BTB hit on one predicts taken regardless of the counter.
        assign o_taken = o_hit & (q_jal | cnt_q[1]);

        logic unused_ok;
        assign unused_ok = &{1'b0, ghr, i_pc[BTB_N+1:2], i_next_pc[31:BHT_M+2], i_next_pc[1:0],
                             i_upd_pc[1:0], i_upd_btb[1:0], i_upd_taken, i_upd_cond};
      end
    end
  endgenerate

endmodule : predictor
