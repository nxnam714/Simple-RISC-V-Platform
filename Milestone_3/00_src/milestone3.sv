`ifndef IMEM_START_ADDR
    `define IMEM_START_ADDR 32'h8000_0000
`endif

`ifndef IMEM_ADDR_WIDTH
    `define IMEM_ADDR_WIDTH 16
`endif

`ifndef DMEM_START_ADDR
    `define DMEM_START_ADDR 32'h8400_0000
`endif

`ifndef DMEM_ADDR_WIDTH
    `define DMEM_ADDR_WIDTH 14
`endif

`ifndef PROGRAMFILE
    `define PROGRAMFILE ""
`endif

module milestone3 (
    input  logic        i_clk         ,
    input  logic        i_rstn        ,
    // Switch & Button
    input  logic [17:0] i_sw          ,
    input  logic [ 3:0] i_key         ,
    // LED
    output logic [31:0] o_ledr        ,
    output logic [31:0] o_ledg        ,
    output logic [31:0] o_ledb        ,
    // HEX
    output logic [ 6:0] o_hex0        ,
    output logic [ 6:0] o_hex1        ,
    output logic [ 6:0] o_hex2        ,
    output logic [ 6:0] o_hex3        ,
    output logic [ 6:0] o_hex4        ,
    output logic [ 6:0] o_hex5        ,
    output logic [ 6:0] o_hex6        ,
    output logic [ 6:0] o_hex7        ,
    // GPIO
    input  logic [31:0] i_gpio_in     ,
    output logic [31:0] o_gpio_out    ,
    output logic [31:0] o_gpio_dir    ,
    // HPS Lightweight bridge interface to the calculator mailbox
    input  logic        i_hps_clk         ,
    input  logic        i_hps_reset_n     ,
    input  logic [ 4:0] i_hps_address     ,
    input  logic        i_hps_read        ,
    input  logic        i_hps_write       ,
    input  logic [31:0] i_hps_writedata   ,
    input  logic [ 3:0] i_hps_byteenable  ,
    output logic [31:0] o_hps_readdata    ,
    output logic        o_hps_waitrequest ,
    // External SDRAM (used by the active FPGA project)
    output logic [12:0] o_dram_addr   ,
    output logic [ 1:0] o_dram_ba     ,
    output logic        o_dram_ldqm   ,
    output logic        o_dram_udqm   ,
    output logic        o_dram_ras_n  ,
    output logic        o_dram_cas_n  ,
    output logic        o_dram_cke    ,
    output logic        o_dram_clk    ,
    output logic        o_dram_we_n   ,
    output logic        o_dram_cs_n   ,
    inout  wire  [15:0] io_dram_dq    ,
    // Debug Interface
    output logic        o_event_valid ,
    output logic [31:0] o_event_data  ,
    output logic        o_print_valid ,
    output logic [ 7:0] o_print_char  ,
    output logic        o_halt        ,
    output logic        o_db_valid
);

  // ---------------------------------------------------------------------------
  // Processor <-> IMEM
  // ---------------------------------------------------------------------------
  logic [31:0] core_imem_addr;
  logic [31:0] imem_core_rdata;
  logic        core_stall;

  // Processor load/store port <-> bus
  logic [31:0] core_bus_addr;
  logic [31:0] core_bus_wdata;
  logic [ 3:0] core_bus_bmsk;
  logic        core_bus_rden;
  logic        core_bus_wren;
  logic [31:0] bus_core_rdata;

  // Bus <-> devices
  logic        dmem_rden, dmem_wren, led_wren, hex_wren, timer_wren, gpio_wren, mailbox_wren, test_wren;
  logic [31:0] dmem_rdata, led_rdata, hex_rdata, sw_rdata, key_rdata, timer_rdata, gpio_rdata, mailbox_rdata;
  logic [11:0] dev_addr;

  assign dev_addr = core_bus_addr[11:0];

  // ---------------------------------------------------------------------------
  // Milestone 2 single-cycle processor (with stall support for external memory)
  // ---------------------------------------------------------------------------
  singlecycle u_core (
    .i_clk        (i_clk          ),
    .i_rstn       (i_rstn         ),
    .i_stall      (core_stall     ),
    .o_db_valid   (o_db_valid     ),
    .o_imem_addr  (core_imem_addr ),
    .i_imem_rdata (imem_core_rdata),
    .o_dmem_addr  (core_bus_addr  ),
    .o_dmem_wdata (core_bus_wdata ),
    .o_dmem_bmsk  (core_bus_bmsk  ),
    .o_dmem_rden  (core_bus_rden  ),
    .o_dmem_wren  (core_bus_wren  ),
    .i_dmem_rdata (bus_core_rdata )
  );

  imem #(
    .START_ADDR  (`IMEM_START_ADDR),
    .ADDR_WIDTH  (`IMEM_ADDR_WIDTH),
    .PROGRAMFILE (`PROGRAMFILE    )
  ) u_imem (
    .i_clk  (i_clk          ),
    .i_addr (core_imem_addr ),
    .o_data (imem_core_rdata)
  );

  // ---------------------------------------------------------------------------
  // Simple bus
  // ---------------------------------------------------------------------------
  mcu_bus u_bus (
    .i_core_addr   (core_bus_addr ),
    .i_core_rden   (core_bus_rden ),
    .i_core_wren   (core_bus_wren ),
    .o_core_rdata  (bus_core_rdata),
    .o_dmem_rden   (dmem_rden     ),
    .o_dmem_wren   (dmem_wren     ),
    .o_led_wren    (led_wren      ),
    .o_hex_wren    (hex_wren      ),
    .o_timer_wren  (timer_wren    ),
    .o_gpio_wren   (gpio_wren     ),
    .o_mailbox_wren(mailbox_wren  ),
    .o_test_wren   (test_wren     ),
    .i_dmem_rdata  (dmem_rdata    ),
    .i_led_rdata   (led_rdata     ),
    .i_hex_rdata   (hex_rdata     ),
    .i_sw_rdata    (sw_rdata      ),
    .i_key_rdata   (key_rdata     ),
    .i_timer_rdata (timer_rdata   ),
    .i_gpio_rdata  (gpio_rdata    ),
    .i_mailbox_rdata(mailbox_rdata)
  );

  // ---------------------------------------------------------------------------
  // Devices
  // ---------------------------------------------------------------------------
`ifdef USE_SDRAM
  sdram_controller u_sdram (
    .i_clk        (i_clk         ),
    .i_rstn       (i_rstn        ),
    .i_addr       (core_bus_addr ),
    .i_wdata      (core_bus_wdata),
    .i_bmsk       (core_bus_bmsk ),
    .i_rden       (dmem_rden     ),
    .i_wren       (dmem_wren     ),
    .o_rdata      (dmem_rdata    ),
    .o_stall      (core_stall    ),
    .o_dram_addr  (o_dram_addr   ),
    .o_dram_ba    (o_dram_ba     ),
    .o_dram_ldqm  (o_dram_ldqm   ),
    .o_dram_udqm  (o_dram_udqm   ),
    .o_dram_ras_n (o_dram_ras_n  ),
    .o_dram_cas_n (o_dram_cas_n  ),
    .o_dram_cke   (o_dram_cke    ),
    .o_dram_clk   (o_dram_clk    ),
    .o_dram_we_n  (o_dram_we_n   ),
    .o_dram_cs_n  (o_dram_cs_n   ),
    .io_dram_dq   (io_dram_dq    )
  );
`else
  assign o_dram_addr  = 13'd0;
  assign o_dram_ba    = 2'd0;
  assign o_dram_ldqm  = 1'b1;
  assign o_dram_udqm  = 1'b1;
  assign o_dram_ras_n = 1'b1;
  assign o_dram_cas_n = 1'b1;
  assign o_dram_cke   = 1'b0;
  assign o_dram_clk   = 1'b0;
  assign o_dram_we_n  = 1'b1;
  assign o_dram_cs_n  = 1'b1;
  assign io_dram_dq   = 16'bz;

`ifdef ALTERA_PROJECT
  // Synchronous M10K DMEM read takes 1 clock cycle; stall the single-cycle
  // core for 1 cycle on each DMEM load so o_rdata is valid before writeback.
  logic dmem_read_valid;
  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) dmem_read_valid <= 1'b0;
    else         dmem_read_valid <= dmem_rden & ~dmem_read_valid;
  end
  assign core_stall = dmem_rden & ~dmem_read_valid;
`else
  assign core_stall = 1'b0;
  logic unused_ok;
  assign unused_ok = &{1'b0, dmem_rden};
`endif

  dmem #(
    .START_ADDR (`DMEM_START_ADDR),
    .ADDR_WIDTH (`DMEM_ADDR_WIDTH)
  ) u_dmem (
    .i_clk   (i_clk         ),
    .i_addr  (core_bus_addr ),
    .i_wdata (core_bus_wdata),
    .i_bmsk  (core_bus_bmsk ),
    .i_wren  (dmem_wren     ),
    .o_rdata (dmem_rdata    )
  );
`endif

  led_dev u_led (
    .i_clk   (i_clk         ),
    .i_rstn  (i_rstn        ),
    .i_addr  (dev_addr      ),
    .i_wdata (core_bus_wdata),
    .i_bmsk  (core_bus_bmsk ),
    .i_wren  (led_wren      ),
    .o_rdata (led_rdata     ),
    .o_ledr  (o_ledr        ),
    .o_ledg  (o_ledg        ),
    .o_ledb  (o_ledb        )
  );

  hex_dev u_hex (
    .i_clk   (i_clk         ),
    .i_rstn  (i_rstn        ),
    .i_addr  (dev_addr      ),
    .i_wdata (core_bus_wdata),
    .i_bmsk  (core_bus_bmsk ),
    .i_wren  (hex_wren      ),
    .o_rdata (hex_rdata     ),
    .o_hex0  (o_hex0        ),
    .o_hex1  (o_hex1        ),
    .o_hex2  (o_hex2        ),
    .o_hex3  (o_hex3        ),
    .o_hex4  (o_hex4        ),
    .o_hex5  (o_hex5        ),
    .o_hex6  (o_hex6        ),
    .o_hex7  (o_hex7        )
  );

  // Switches: bit = 1 when the switch is on.
  input_dev u_sw (
    .i_addr  (dev_addr          ),
    .i_value ({14'h0, i_sw}     ),
    .o_rdata (sw_rdata          )
  );

  // Buttons: pins are active low, register reads 1 while pressed.
  input_dev u_key (
    .i_addr  (dev_addr          ),
    .i_value ({28'h0, ~i_key}   ),
    .o_rdata (key_rdata         )
  );

  timer_dev u_timer (
    .i_clk   (i_clk         ),
    .i_rstn  (i_rstn        ),
    .i_addr  (dev_addr      ),
    .i_wdata (core_bus_wdata),
    .i_bmsk  (core_bus_bmsk ),
    .i_wren  (timer_wren    ),
    .o_rdata (timer_rdata   )
  );

  gpio_dev u_gpio (
    .i_clk      (i_clk         ),
    .i_rstn     (i_rstn        ),
    .i_addr     (dev_addr      ),
    .i_wdata    (core_bus_wdata),
    .i_bmsk     (core_bus_bmsk ),
    .i_wren     (gpio_wren     ),
    .o_rdata    (gpio_rdata    ),
    .i_gpio_in  (i_gpio_in     ),
    .o_gpio_out (o_gpio_out    ),
    .o_gpio_dir (o_gpio_dir    )
  );

  hps_mcu_mailbox u_hps_mcu_mailbox (
    .i_hps_clk         (i_hps_clk          ),
    .i_hps_reset_n     (i_hps_reset_n      ),
    .i_hps_address     (i_hps_address      ),
    .i_hps_read        (i_hps_read         ),
    .i_hps_write       (i_hps_write        ),
    .i_hps_writedata   (i_hps_writedata    ),
    .i_hps_byteenable  (i_hps_byteenable   ),
    .o_hps_readdata    (o_hps_readdata     ),
    .o_hps_waitrequest (o_hps_waitrequest  ),
    .i_mcu_clk         (i_clk              ),
    .i_mcu_reset_n     (i_rstn             ),
    .i_mcu_addr        (dev_addr           ),
    .i_mcu_wdata       (core_bus_wdata     ),
    .i_mcu_bmsk        (core_bus_bmsk      ),
    .i_mcu_wren        (mailbox_wren       ),
    .o_mcu_rdata       (mailbox_rdata      )
  );

  // Testbench device: combinational outputs, never registered.
  tb_device u_tb_device (
    .i_addr        (dev_addr      ),
    .i_wdata       (core_bus_wdata),
    .i_wren        (test_wren     ),
    .o_event_valid (o_event_valid ),
    .o_event_data  (o_event_data  ),
    .o_print_valid (o_print_valid ),
    .o_print_char  (o_print_char  ),
    .o_halt        (o_halt        )
  );

endmodule
