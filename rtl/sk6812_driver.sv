// sk6812_driver.sv
//
// Drives a strip of SK6812 (plain RGB, 3 bytes/pixel, GRB order) LEDs
// over a single data line -- this is what feeds the level shifter's A1
// input (which comes out the other side on B1 to the LED strip).
//
// SK6812 timing (datasheet, T_H = high time, T_L = low time):
//   '0' bit:  T0H = 300 ns   T0L = 900 ns
//   '1' bit:  T1H = 600 ns   T1L = 600 ns
//   reset:    >= 80 us line low
//
// Pixel data is supplied as a flattened array (NUM_LEDS * 24 bits),
// MSB = LED 0's G byte. The driver free-runs: it continuously redraws
// the strip at roughly REFRESH_HZ, always sending whatever is currently
// in `pixels` -- so the top level just needs to keep `pixels` updated
// and the strip will pick up changes on the next refresh (well under
// 20 ms later, i.e. imperceptible).

module sk6812_driver #(
    parameter int unsigned CLK_FREQ_HZ = 100_000_000,
    parameter int unsigned NUM_LEDS    = 15,
    parameter int unsigned REFRESH_HZ  = 200   // redraw period; plenty fast, well
                                                // above the 80us/frame reset floor
) (
    input  logic                              clk,
    input  logic                              rst_n,
    input  logic [NUM_LEDS*24-1:0]            pixels,   // {LED0_G,LED0_R,LED0_B, LED1_G,...}
    output logic                              dout
);

    // ---- timing constants, in clk cycles ----
    localparam int NS_PER_CYC = 1_000_000_000 / CLK_FREQ_HZ;
    localparam int T0H_CYC = (300  + NS_PER_CYC - 1) / NS_PER_CYC;
    localparam int T0L_CYC = (900  + NS_PER_CYC - 1) / NS_PER_CYC;
    localparam int T1H_CYC = (600  + NS_PER_CYC - 1) / NS_PER_CYC;
    localparam int T1L_CYC = (600  + NS_PER_CYC - 1) / NS_PER_CYC;
    localparam int RES_CYC = (100_000 + NS_PER_CYC - 1) / NS_PER_CYC; // 100us, margin over 80us min
    localparam int REFRESH_PERIOD_CYC = CLK_FREQ_HZ / REFRESH_HZ;

    localparam int TOTAL_BITS = NUM_LEDS * 24;

    typedef enum logic [2:0] {
        S_WAIT_REFRESH,
        S_LOAD,
        S_BIT_HIGH,
        S_BIT_LOW,
        S_RESET
    } state_t;

    state_t                     state;
    logic [NUM_LEDS*24-1:0]     shreg;
    int unsigned                bit_idx;     // which bit of shreg we're sending (counts down)
    int unsigned                cyc_cnt;
    int unsigned                refresh_cnt;
    logic                       cur_bit;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_WAIT_REFRESH;
            dout        <= 1'b0;
            shreg       <= '0;
            bit_idx     <= 0;
            cyc_cnt     <= 0;
            refresh_cnt <= 0;
        end else begin
            unique case (state)

                S_WAIT_REFRESH: begin
                    dout <= 1'b0;
                    if (refresh_cnt == REFRESH_PERIOD_CYC - 1) begin
                        refresh_cnt <= 0;
                        shreg       <= pixels;      // snapshot current pixel data
                        bit_idx     <= TOTAL_BITS - 1;
                        state       <= S_LOAD;
                    end else begin
                        refresh_cnt <= refresh_cnt + 1;
                    end
                end

                S_LOAD: begin
                    cur_bit <= shreg[bit_idx];
                    cyc_cnt <= 0;
                    dout    <= 1'b1;
                    state   <= S_BIT_HIGH;
                end

                S_BIT_HIGH: begin
                    // high time depends on whether this bit is a 0 or 1
                    if ((cur_bit && cyc_cnt == T1H_CYC - 1) ||
                        (!cur_bit && cyc_cnt == T0H_CYC - 1)) begin
                        dout    <= 1'b0;
                        cyc_cnt <= 0;
                        state   <= S_BIT_LOW;
                    end else begin
                        cyc_cnt <= cyc_cnt + 1;
                    end
                end

                S_BIT_LOW: begin
                    if ((cur_bit && cyc_cnt == T1L_CYC - 1) ||
                        (!cur_bit && cyc_cnt == T0L_CYC - 1)) begin
                        if (bit_idx == 0) begin
                            cyc_cnt <= 0;
                            state   <= S_RESET;
                        end else begin
                            bit_idx <= bit_idx - 1;
                            cyc_cnt <= 0;
                            dout    <= 1'b1;
                            state   <= S_LOAD;
                        end
                    end else begin
                        cyc_cnt <= cyc_cnt + 1;
                    end
                end

                S_RESET: begin
                    dout <= 1'b0;
                    if (cyc_cnt == RES_CYC - 1) begin
                        refresh_cnt <= 0;
                        state       <= S_WAIT_REFRESH;
                    end else begin
                        cyc_cnt <= cyc_cnt + 1;
                    end
                end

                default: state <= S_WAIT_REFRESH;
            endcase
        end
    end

endmodule
