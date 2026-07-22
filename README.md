# Clap Lights — FPGA RTL (v1)

SystemVerilog for the Arty A7-100T side of the project: read the mic through
the MCP3201 ADC over the Pmod header, detect claps vs. ambient loudness, and
drive the SK6812 strip through the level shifter.

## Files

**rtl/**
- `spi_adc_master.sv` — free-running SPI master for the MCP3201 (Mode 0,0, 12-bit)
- `envelope_follower.sv` — rectify + leaky-integrator smoothing (instantiate twice: fast + slow)
- `clap_detector.sv` — fast-vs-slow-envelope spike detector with a refractory period
- `sk6812_driver.sv` — one-wire SK6812 (GRB) strip driver, auto-refreshing
- `clap_lights_top.sv` — wires it all together + the volume-bar / clap-flash / idle-drift color logic

**sim/**
- `tb_spi_adc_master.sv` — checks 6 test values read back bit-correct across back-to-back conversions
- `tb_sk6812_driver.sv` — measures every high pulse and checks it lands inside the datasheet's T0H/T1H tolerance windows

## What's actually been verified (via Icarus Verilog simulation, not just written)

- **SPI master**: passes all 6 test vectors, including alternating-bit patterns that would expose a misalignment. Simulation caught a real bug — SCLK was staying stuck high between conversions instead of returning to idle-low, which caused every conversion after the first to sample one bit off. Fixed and re-verified.
- **SK6812 driver**: 48 bits (2 test LEDs) all measured within the datasheet's T0H/T0L/T1H/T1L windows.
- **Top-level**: elaborates cleanly and runs without errors with all modules instantiated together.

## What's NOT yet verified

- `envelope_follower.sv` and `clap_detector.sv` don't have dedicated testbenches yet — no synthetic "clap" waveform has been run through them to confirm the threshold/refractory logic behaves as intended. Worth doing before trusting the clap-detection behavior on hardware.
- The color-mapping logic in the top level (bar graph / flash / idle drift) hasn't been simulated against realistic envelope inputs either — only smoke-tested that it elaborates.
- No XDC pin constraints file yet — pins aren't bound to actual Arty A7-100T package pins.

## Pin mapping (from the reviewed KiCad netlist)

| Pmod J1 pin | Signal |
|---|---|
| 1 | ADC SCLK |
| 4 | ADC DOUT |
| 8 | ADC CS/SHDN |
| 10 | LED data out (into level shifter A1 → B1 → strip) |
| 5, 11 | GND |
| 6, 12 | VCC |

## Suggested next steps

1. Write testbenches for `envelope_follower`/`clap_detector` with a synthetic clap-like waveform (quiet baseline + sharp spike) to confirm detection and refractory timing before trusting it on hardware.
2. Write the XDC constraints file mapping `clk`/`adc_sclk`/`adc_cs_n`/`adc_dout`/`led_dout` to real Arty A7-100T pins (100 MHz onboard clock + the Pmod connector you're using).
3. Bring up on real hardware once the breadboard circuit is built — start with `--selftest`-style bring-up (similar to what you did on the trading engine): verify `adc_sclk`/`adc_cs_n` toggle correctly on a scope/logic analyzer before trusting the full chain.
4. Tune `THRESH_MULT`, `ABS_FLOOR`, and the two `SHIFT` time constants against your actual mic/op-amp output levels — the values here are reasonable starting guesses, not calibrated against real hardware.
