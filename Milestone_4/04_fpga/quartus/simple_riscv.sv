// DE10-Standard / DE2 board wrapper for the Milestone 4 pipelined MCU.
//  - 50 MHz board clock drives the MCU directly (the SDC constrains this clock).
//  - KEY[0] is the active-low reset; it is asserted asynchronously and released
//    synchronously (2-FF synchronizer). Switches and keys are synchronized as well.
//  - GPIO pins use tri-state buffers. Simulation-only ports are left unconnected.
module simple_riscv (
    input  logic        CLOCK_50,
    input  logic [9:0]  SW,
    input  logic [3:0]  KEY,
    output logic [9:0]  LEDR,
    output logic [6:0]  HEX0,
    output logic [6:0]  HEX1,
    output logic [6:0]  HEX2,
    output logic [6:0]  HEX3,
    output logic [6:0]  HEX4,
    output logic [6:0]  HEX5,
    inout  wire  [35:0] GPIO
);

  // ---------------------------------------------------------------------------
  // Reset and input synchronizers
  // ---------------------------------------------------------------------------
  logic [1:0] rst_sync;
  logic       rstn;
  logic [9:0] sw_s1, sw_s2;
  logic [3:0] key_s1, key_s2;
  logic [31:0] gpio_s1, gpio_s2;

  always_ff @(posedge CLOCK_50 or negedge KEY[0]) begin
    if (!KEY[0]) rst_sync <= 2'b00;
    else         rst_sync <= {rst_sync[0], 1'b1};
  end
  assign rstn = rst_sync[1];

  always_ff @(posedge CLOCK_50) begin
    sw_s1   <= SW;
    sw_s2   <= sw_s1;
    key_s1  <= KEY;
    key_s2  <= key_s1;
    gpio_s1 <= GPIO[31:0];
    gpio_s2 <= gpio_s1;
  end

  // ---------------------------------------------------------------------------
  // GPIO tri-state buffers
  // ---------------------------------------------------------------------------
  logic [31:0] gpio_out, gpio_dir;
  logic [31:0] ledr_internal, ledg_unused, ledb_unused;
  logic [6:0]  hex6_unused, hex7_unused;

  genvar pin;
  generate
    for (pin = 0; pin != 32; pin++) begin : gpio_pins
      assign GPIO[pin] = gpio_dir[pin] ? gpio_out[pin] : 1'bz;
    end
  endgenerate
  assign GPIO[35:32] = 4'bz;
  assign LEDR        = ledr_internal[9:0];

  milestone4 u_mcu (
    .i_clk         (CLOCK_50       ),
    .i_rstn        (rstn           ),
    .i_sw          ({8'b0, sw_s2}  ),
    .i_key         (key_s2         ),
    .o_ledr        (ledr_internal  ),
    .o_ledg        (ledg_unused    ),
    .o_ledb        (ledb_unused    ),
    .o_hex0        (HEX0           ),
    .o_hex1        (HEX1           ),
    .o_hex2        (HEX2           ),
    .o_hex3        (HEX3           ),
    .o_hex4        (HEX4           ),
    .o_hex5        (HEX5           ),
    .o_hex6        (hex6_unused    ),
    .o_hex7        (hex7_unused    ),
    .i_gpio_in     (gpio_s2        ),
    .o_gpio_out    (gpio_out       ),
    .o_gpio_dir    (gpio_dir       ),
    .o_event_valid (               ),
    .o_event_data  (               ),
    .o_print_valid (               ),
    .o_print_char  (               ),
    .o_halt        (               ),
    .o_db_valid    (               ),
    .o_db_branch   (               ),
    .o_db_mispred  (               )
  );

endmodule
