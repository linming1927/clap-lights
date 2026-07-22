// spi_adc_master.sv
//
// Free-running SPI master for the MCP3201 (12-bit, single-channel ADC,
// SPI Mode 0,0). Continuously performs conversions back-to-back and
// pulses sample_valid for one clk cycle each time a fresh 12-bit result
// is latched into `sample`.
//
// MCP3201 timing (datasheet DS21290F):
//   - CS falls, device starts sampling on the first SCLK rising edge.
//   - Sample period ends ~1.5 clocks later; a low "null bit" appears.
//   - Next 12 SCLK cycles clock out the result, MSB first, DOUT changes
//     on the falling edge (so a Mode 0,0 master samples on the rising edge).
//   - tSUCS (CS fall to first CLK rising edge)  >= 100 ns
//   - tCSH  (CS must be high between conversions) >= 625 ns
//
// This module drives SCLK at CLK_FREQ_HZ / (2*SCLK_DIV), and pads the
// transfer out to 16 SCLK pulses (instead of the minimum ~14) so the
// null bit / sampling Hi-Z period simply shifts out the top of the
// register -- the low 12 bits of the 16-bit shift register are exactly
// the MSB-first conversion result once all 16 pulses are done.

module spi_adc_master #(
    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int SCLK_HZ     = 1_000_000,     // safely under the 1.6 MHz (5V) /
                                                // 0.8 MHz (2.7V) datasheet limits
    parameter int CS_SETUP_NS = 200,           // >= tSUCS (100 ns), with margin
    parameter int CS_HOLD_NS  = 1000           // >= tCSH  (625 ns), with margin
) (
    input  logic        clk,
    input  logic        rst_n,

    // MCP3201 pins
    output logic        sclk,
    output logic        cs_n,
    input  logic        dout,

    // Result interface
    output logic [11:0] sample,
    output logic         sample_valid   // 1-cycle strobe
);

    localparam int HALF_PERIOD_CYC = CLK_FREQ_HZ / SCLK_HZ / 2;
    localparam int CS_SETUP_CYC    = (CLK_FREQ_HZ / 1_000_000_000) * CS_SETUP_NS + 1;
    localparam int CS_HOLD_CYC     = (CLK_FREQ_HZ / 1_000_000_000) * CS_HOLD_NS + 1;

    typedef enum logic [2:0] {
        S_IDLE,
        S_CS_SETUP,
        S_SHIFT_LOW,   // SCLK low half of a bit period
        S_SHIFT_HIGH,  // SCLK high half of a bit period (sample dout here)
        S_CS_HOLD
    } state_t;

    state_t          state;
    int unsigned      div_cnt;
    int unsigned      wait_cnt;
    logic [3:0]       bit_cnt;     // counts 0..15 (16 SCLK pulses per conversion)
    logic [15:0]      shreg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            sclk         <= 1'b0;
            cs_n         <= 1'b1;
            div_cnt      <= '0;
            wait_cnt     <= '0;
            bit_cnt      <= '0;
            shreg        <= '0;
            sample       <= '0;
            sample_valid <= 1'b0;
        end else begin
            sample_valid <= 1'b0; // default; pulsed explicitly below

            unique case (state)
                S_IDLE: begin
                    cs_n     <= 1'b0;
                    sclk     <= 1'b0;
                    wait_cnt <= 0;
                    state    <= S_CS_SETUP;
                end

                S_CS_SETUP: begin
                    if (wait_cnt == CS_SETUP_CYC - 1) begin
                        wait_cnt <= 0;
                        div_cnt  <= 0;
                        bit_cnt  <= 0;
                        shreg    <= '0;
                        state    <= S_SHIFT_LOW;
                    end else begin
                        wait_cnt <= wait_cnt + 1;
                    end
                end

                // SCLK held low for HALF_PERIOD_CYC cycles, then rises
                S_SHIFT_LOW: begin
                    sclk <= 1'b0;
                    if (div_cnt == HALF_PERIOD_CYC - 1) begin
                        div_cnt <= 0;
                        state   <= S_SHIFT_HIGH;
                    end else begin
                        div_cnt <= div_cnt + 1;
                    end
                end

                // SCLK held high for HALF_PERIOD_CYC cycles; sample DOUT
                // on the first cycle of the high phase (rising edge).
                S_SHIFT_HIGH: begin
                    sclk <= 1'b1;
                    if (div_cnt == 0) begin
                        shreg <= {shreg[14:0], dout};
                    end
                    if (div_cnt == HALF_PERIOD_CYC - 1) begin
                        div_cnt <= 0;
                        if (bit_cnt == 4'd15) begin
                            cs_n         <= 1'b1;
                            sclk         <= 1'b0;
                            sample       <= shreg[11:0];
                            sample_valid <= 1'b1;
                            wait_cnt     <= 0;
                            state        <= S_CS_HOLD;
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                            state   <= S_SHIFT_LOW;
                        end
                    end else begin
                        div_cnt <= div_cnt + 1;
                    end
                end

                S_CS_HOLD: begin
                    if (wait_cnt == CS_HOLD_CYC - 1) begin
                        state <= S_IDLE;
                    end else begin
                        wait_cnt <= wait_cnt + 1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
