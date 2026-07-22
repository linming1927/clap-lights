# Clap Lights — FPGA RTL (v2)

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
- `arty_top.sv` — board-level wrapper: maps clap_lights_top's clean ports onto real Arty A7-100T signal names (clock, reset button, Pmod JA). **This is the file Vivado should treat as top-level**, not `clap_lights_top.sv` directly.

**sim/**
- `tb_spi_adc_master.sv` — checks 6 test values read back bit-correct across back-to-back conversions
- `tb_sk6812_driver.sv` — measures every high pulse and checks it lands inside the datasheet's T0H/T1H tolerance windows
- `tb_clap_detection.sv` — feeds a synthetic quiet-baseline / clap-burst / quiet / clap-burst waveform through the real envelope_follower + clap_detector modules and checks pulses fire exactly once per clap, with the refractory period correctly blocking re-triggers

**xdc/**
- `clap_lights_arty.xdc` — pin constraints for `arty_top.sv`, values taken from Digilent's official master XDC

## What's actually been verified (via Icarus Verilog simulation, not just written)

- **SPI master**: passes all 6 test vectors across back-to-back conversions. Simulation caught a real bug — SCLK was staying stuck high between conversions instead of returning to idle-low, corrupting every read after the first. Fixed and re-verified.
- **SK6812 driver**: 48 bits (2 test LEDs) all measured within the datasheet's T0H/T0L/T1H/T1L windows.
- **Envelope follower + clap detector**: simulation caught a second real bug — a classic signed/unsigned mixing issue where adding a signed (possibly negative) delta to the unsigned envelope register made Verilog silently treat the whole expression as unsigned. Every decay step (envelope should be shrinking) instead got misread as a huge positive jump, so the envelope could climb but never really settle back down. Fixed by doing the whole update in an explicit signed temporary before truncating back into the envelope register. Re-verified: baseline settles near zero and stays there, a clap produces exactly one pulse, a second clap immediately after is correctly blocked by the refractory period, and a third clap after the refractory period expires fires again.
- **Top-level + arty_top**: both elaborate and run cleanly with everything instantiated together.

## What's NOT yet verified

- The color-mapping logic in the top level (bar graph / flash / idle drift) hasn't been simulated against realistic envelope inputs — only smoke-tested that it elaborates and runs without crashing.
- Nothing has touched real hardware yet — all of the above is simulation only.
- `THRESH_MULT`, `ABS_FLOOR`, and the two `SHIFT` time constants are reasonable starting guesses, not calibrated against your actual mic/op-amp output levels.

## Pin mapping (from the reviewed KiCad netlist)

| Pmod J1 pin | Signal | Arty A7-100T pin (JA, per arty_top.sv / XDC) |
|---|---|---|
| 1 | ADC SCLK | G13 |
| 4 | ADC DOUT | D12 |
| 8 | ADC CS/SHDN | B18 |
| 10 | LED data out (into level shifter A1 → B1 → strip) | K16 |
| 5, 11 | GND | — |
| 6, 12 | VCC | — |

**Important assumption:** `arty_top.sv` and the XDC file assume your board plugs into **Pmod header JA**. If you're using JB/JC/JD instead, the pin numbers are different — swap them from Digilent's master XDC (there's a comment at the top of both files noting this).

## Suggested next steps

1. Write a testbench for the top-level color-mapping logic (bar graph / flash / idle drift) against realistic envelope inputs, before trusting it on hardware.
2. Bring up on real hardware once the breadboard circuit is built — start with something like your trading-engine project's `--selftest` approach: verify `adc_sclk`/`adc_cs_n` toggle correctly on a scope/logic analyzer before trusting the full chain.
3. Tune `THRESH_MULT`, `ABS_FLOOR`, and the two `SHIFT` time constants against your actual mic/op-amp output levels once you can see real envelope values (e.g. over UART, or with an ILA).
4. Double-check which Pmod header (JA/JB/JC/JD) you're actually using and update `arty_top.sv` + the XDC file if it's not JA.

