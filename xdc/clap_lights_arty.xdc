# clap_lights_arty.xdc
#
# Constraints for arty_top.sv on the Arty A7-100T.
# Pin locations taken from Digilent's official Arty-A7-100-Master.xdc.
#
# ASSUMPTION: Pmod header JA is used. If you're plugging into JB/JC/JD
# instead, swap these PACKAGE_PIN values for the corresponding header's
# pins (see Digilent's master XDC) and rename the ports in arty_top.sv.

## Clock signal (100 MHz onboard oscillator)
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { CLK100MHZ }]; #Sch=gclk[100]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { CLK100MHZ }];

## Reset button (BTN0) -- active-high on the board; inverted to active-low inside arty_top.sv
set_property -dict { PACKAGE_PIN D9    IOSTANDARD LVCMOS33 } [get_ports { btn[0] }]; #Sch=btn[0]

## Pmod Header JA -- only the 4 pins actually used are uncommented
set_property -dict { PACKAGE_PIN G13   IOSTANDARD LVCMOS33 } [get_ports { ja[0] }]; #Sch=ja[1]  -> ADC SCLK
#set_property -dict { PACKAGE_PIN B11  IOSTANDARD LVCMOS33 } [get_ports { ja[1] }]; #Sch=ja[2]  -> unused
#set_property -dict { PACKAGE_PIN A11  IOSTANDARD LVCMOS33 } [get_ports { ja[2] }]; #Sch=ja[3]  -> unused
set_property -dict { PACKAGE_PIN D12   IOSTANDARD LVCMOS33 } [get_ports { ja[3] }]; #Sch=ja[4]  -> ADC DOUT
#set_property -dict { PACKAGE_PIN D13  IOSTANDARD LVCMOS33 } [get_ports { ja[4] }]; #Sch=ja[7]  -> unused
set_property -dict { PACKAGE_PIN B18   IOSTANDARD LVCMOS33 } [get_ports { ja[5] }]; #Sch=ja[8]  -> ADC CS/SHDN
#set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 } [get_ports { ja[6] }]; #Sch=ja[9]  -> unused
set_property -dict { PACKAGE_PIN K16   IOSTANDARD LVCMOS33 } [get_ports { ja[7] }]; #Sch=ja[10] -> LED data (through level shifter)
