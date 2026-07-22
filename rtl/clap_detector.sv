// clap_detector.sv
//
// Flags a "clap" when the fast envelope spikes well above the slow
// (baseline/ambient) envelope -- distinguishing a sharp transient from
// just generally being loud. Two conditions must both hold:
//   1. fast_env > slow_env * THRESH_MULT    (relative spike)
//   2. fast_env > ABS_FLOOR                 (absolute noise floor, so a
//                                             near-silent room's tiny
//                                             baseline doesn't make any
//                                             small bump look huge)
// A refractory counter blocks re-triggering for REFRACTORY_CYCLES after
// each detected clap, so one clap yields one pulse instead of a burst
// while the envelope decays back down.

module clap_detector #(
    parameter int unsigned THRESH_MULT      = 3,          // fast > slow*3
    parameter int unsigned ABS_FLOOR        = 12'd150,
    parameter int unsigned REFRACTORY_CYCLES = 32'd15_000_000 // ~150 ms @ 100 MHz sample-strobe-gated below
) (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         new_sample,      // gate: only evaluate on fresh envelope updates
    input  logic [11:0]  fast_env,
    input  logic [11:0]  slow_env,
    output logic         clap_pulse       // 1-cycle strobe
);

    logic [31:0] refractory_cnt;
    logic [14:0] slow_scaled; // slow_env * THRESH_MULT, room for headroom bits
    logic        spike;

    always_comb begin
        slow_scaled = slow_env * THRESH_MULT;
        spike       = (fast_env > slow_scaled) && (fast_env > ABS_FLOOR);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            refractory_cnt <= '0;
            clap_pulse     <= 1'b0;
        end else begin
            clap_pulse <= 1'b0;

            if (refractory_cnt != 0) begin
                refractory_cnt <= refractory_cnt - 1'b1;
            end else if (new_sample && spike) begin
                clap_pulse     <= 1'b1;
                refractory_cnt <= REFRACTORY_CYCLES;
            end
        end
    end

endmodule
