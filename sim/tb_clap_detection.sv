`timescale 1ns/1ps
//
// Feeds a synthetic sample stream (quiet baseline noise, then a sharp
// "clap" burst, then quiet again, then a second clap after the refractory
// period) through the real envelope_follower + clap_detector modules and
// checks clap_pulse fires exactly when expected -- once per real clap,
// not re-triggering during the refractory window, and firing again once
// it's expired.
//
// Time constants (SHIFT) and REFRACTORY_CYCLES are overridden to small
// values here purely so the testbench doesn't have to simulate hundreds
// of milliseconds of real time -- clap_lights_top.sv uses the production
// values (SHIFT=4/12, ~150ms refractory).

module tb_clap_detection;

    logic clk = 0;
    logic rst_n = 0;
    always #5 clk = ~clk; // 100 MHz

    logic [11:0] sample;
    logic        new_sample;
    logic [11:0] fast_env, slow_env;
    logic        clap_pulse;

    envelope_follower #(.SHIFT(3)) u_fast (
        .clk(clk), .rst_n(rst_n), .new_sample(new_sample), .sample(sample), .envelope(fast_env)
    );
    envelope_follower #(.SHIFT(8)) u_slow (
        .clk(clk), .rst_n(rst_n), .new_sample(new_sample), .sample(sample), .envelope(slow_env)
    );
    clap_detector #(
        .THRESH_MULT(3), .ABS_FLOOR(12'd150), .REFRACTORY_CYCLES(2000)
    ) u_clap (
        .clk(clk), .rst_n(rst_n), .new_sample(new_sample),
        .fast_env(fast_env), .slow_env(slow_env), .clap_pulse(clap_pulse)
    );

    integer pulse_count = 0;
    always @(posedge clk) if (clap_pulse) pulse_count = pulse_count + 1;

    // Drive one "sample" every 20 clk cycles (rate doesn't matter for this
    // unit test -- only relative timing between events does).
    task automatic feed_sample(input [11:0] val);
        sample = val;
        new_sample = 1'b1;
        @(posedge clk);
        new_sample = 1'b0;
        repeat (19) @(posedge clk);
    endtask

    task automatic feed_quiet(input integer n);
        integer k;
        for (k = 0; k < n; k = k + 1) begin
            feed_sample(k[0] ? (12'd2048 + 12'd15) : (12'd2048 - 12'd15));
        end
    endtask

    task automatic feed_clap(input integer n);
        integer k;
        for (k = 0; k < n; k = k + 1) begin
            feed_sample(k[0] ? (12'd2048 + 12'd1800) : (12'd2048 - 12'd200));
        end
    endtask

    integer errors = 0;
    integer count_after_baseline, count_after_clap1, count_after_clap1b, count_after_clap2;

    initial begin
        sample = 12'd2048;
        new_sample = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;

        // 1. Settle on quiet baseline
        feed_quiet(150);
        count_after_baseline = pulse_count;
        if (count_after_baseline != 0) begin
            $display("FAIL: %0d spurious clap_pulse(s) during quiet baseline", count_after_baseline);
            errors = errors + 1;
        end else begin
            $display("PASS: no spurious pulses during %0d quiet samples (fast_env=%0d slow_env=%0d)",
                      150, fast_env, slow_env);
        end

        // 2. First clap burst
        feed_clap(6);
        count_after_clap1 = pulse_count;
        if (count_after_clap1 != count_after_baseline + 1) begin
            $display("FAIL: expected exactly 1 new pulse for clap #1, got %0d", count_after_clap1 - count_after_baseline);
            errors = errors + 1;
        end else begin
            $display("PASS: clap #1 produced exactly 1 pulse (fast_env=%0d slow_env=%0d)", fast_env, slow_env);
        end

        // 3. Immediately feed a second burst WITHIN the refractory window --
        //    should NOT produce another pulse yet.
        feed_clap(4);
        count_after_clap1b = pulse_count;
        if (count_after_clap1b != count_after_clap1) begin
            $display("FAIL: got a pulse during the refractory window (should be blocked)");
            errors = errors + 1;
        end else begin
            $display("PASS: refractory period correctly blocked re-triggering");
        end

        // 4. Let it go quiet and wait well past the refractory period, then clap again
        feed_quiet(150);
        $display("DEBUG before clap2: fast_env=%0d slow_env=%0d threshold=%0d", fast_env, slow_env, slow_env*3);
        feed_clap(6);
        $display("DEBUG after clap2 burst: fast_env=%0d slow_env=%0d", fast_env, slow_env);
        count_after_clap2 = pulse_count;
        if (count_after_clap2 != count_after_clap1b + 1) begin
            $display("FAIL: expected exactly 1 new pulse for clap #2 (after refractory expired), got %0d",
                      count_after_clap2 - count_after_clap1b);
            errors = errors + 1;
        end else begin
            $display("PASS: clap #2 (after refractory expired) produced exactly 1 pulse");
        end

        if (errors == 0) $display("ALL TESTS PASSED");
        else              $display("%0d TEST(S) FAILED", errors);
        $finish;
    end

    initial begin
        #5_000_000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
