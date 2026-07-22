// envelope_follower.sv
//
// Converts a raw 12-bit unsigned ADC sample into a rectified, smoothed
// "loudness" envelope, using a shift-and-add leaky integrator (no
// multipliers needed -- FPGA-friendly).
//
//   centered   = sample - DC_BIAS           (signed)
//   rectified  = |centered|
//   env <= env + ((rectified - env) >>> SHIFT)     each new_sample
//
// Larger SHIFT = slower/smoother envelope (bigger time constant).
// Instantiate this twice at the top level with two different SHIFT
// values to get a "fast" envelope (short time constant, tracks claps
// and speech) and a "slow" envelope (long time constant baseline /
// ambient loudness) for the clap detector to compare against.

module envelope_follower #(
    parameter int unsigned DC_BIAS = 12'd2048,  // nominal ADC midpoint
    parameter int unsigned SHIFT   = 6          // time constant: bigger = slower
) (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         new_sample,      // 1-cycle strobe (from spi_adc_master)
    input  logic [11:0]  sample,
    output logic [11:0]  envelope
);

    logic signed [12:0] centered;
    logic        [11:0] rectified;
    logic signed [12:0] delta;

    always_comb begin
        centered  = signed'({1'b0, sample}) - signed'({1'b0, DC_BIAS});
        rectified = centered[12] ? (~centered + 13'd1) : centered;
        delta     = signed'({1'b0, rectified}) - signed'({1'b0, envelope});
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            envelope <= '0;
        end else if (new_sample) begin
            envelope <= envelope + (delta >>> SHIFT);
        end
    end

endmodule
