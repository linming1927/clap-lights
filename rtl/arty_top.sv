// arty_top.sv
//
// Board-level shell for the Arty A7-100T. This is the file Vivado should
// treat as the actual top module -- it just adapts real board signal names
// (and polarities) to clap_lights_top's clean interface.
//
// ASSUMPTION: this wires the ADC/LED signals to Pmod header JA. If your
// board is plugged into JB/JC/JD instead, change the .ja(...) connections
// below to .jb(...)/.jc(...)/.jd(...) and update the XDC file's port name
// and pin comments to match (the pin numbers themselves differ per header --
// see the Digilent Arty-A7-100-Master.xdc for JB/JC/JD pin lists).
//
// btn[0] is active-HIGH on the Arty (pressed = 1), but clap_lights_top
// wants an active-LOW reset, hence the inversion below.

module arty_top (
    input  logic       CLK100MHZ,
    input  logic [3:0] btn,
    inout  logic [7:0] ja      // only ja[0], ja[3], ja[5], ja[7] are used
);

    logic adc_sclk, adc_cs_n, adc_dout, led_dout;

    clap_lights_top #(
        .CLK_FREQ_HZ(100_000_000),
        .NUM_LEDS   (15)
    ) u_clap_lights (
        .clk     (CLK100MHZ),
        .rst_n   (~btn[0]),      // press BTN0 to reset
        .adc_sclk(adc_sclk),
        .adc_cs_n(adc_cs_n),
        .adc_dout(adc_dout),
        .led_dout(led_dout)
    );

    // Pmod JA physical pin -> ja[] index (per Digilent's master XDC):
    //   pin1->ja[0]  pin2->ja[1]  pin3->ja[2]  pin4->ja[3]
    //   pin7->ja[4]  pin8->ja[5]  pin9->ja[6]  pin10->ja[7]
    assign ja[0] = adc_sclk;   // Pmod pin 1  -> ADC SCLK
    assign adc_dout = ja[3];   // Pmod pin 4  -> ADC DOUT
    assign ja[5] = adc_cs_n;   // Pmod pin 8  -> ADC CS/SHDN
    assign ja[7] = led_dout;   // Pmod pin 10 -> level shifter A1 (LED data)
    // ja[1], ja[2], ja[4], ja[6] intentionally unused (pins 2,3,7,9 -- match
    // the "unconnected" pins confirmed in the KiCad netlist)

endmodule
