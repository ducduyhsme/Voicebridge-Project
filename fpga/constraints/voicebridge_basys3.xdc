## ============================================================================
## voicebridge_basys3.xdc - Constraint cho voicebridge_top tren Basys 3
## Artix-7 xc7a35tcpg236-1 (chan lay theo Basys-3-Master.xdc cua Digilent)
## ============================================================================

## ---- Clock 100 MHz ----
set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports clk]

## ---- Nut bam ----
set_property -dict { PACKAGE_PIN U18  IOSTANDARD LVCMOS33 } [get_ports btnC]
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS33 } [get_ports btnU]
set_property -dict { PACKAGE_PIN U17  IOSTANDARD LVCMOS33 } [get_ports btnD]
set_property -dict { PACKAGE_PIN W19  IOSTANDARD LVCMOS33 } [get_ports btnL]
set_property -dict { PACKAGE_PIN T17  IOSTANDARD LVCMOS33 } [get_ports btnR]

## ---- Cong tac SW[3:0] ----
set_property -dict { PACKAGE_PIN V17  IOSTANDARD LVCMOS33 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN V16  IOSTANDARD LVCMOS33 } [get_ports {sw[1]}]
set_property -dict { PACKAGE_PIN W16  IOSTANDARD LVCMOS33 } [get_ports {sw[2]}]
set_property -dict { PACKAGE_PIN W17  IOSTANDARD LVCMOS33 } [get_ports {sw[3]}]

## ---- INMP441 tren Pmod JA hang tren ----
set_property -dict { PACKAGE_PIN J1   IOSTANDARD LVCMOS33 } [get_ports mic_sck]
set_property -dict { PACKAGE_PIN L2   IOSTANDARD LVCMOS33 } [get_ports mic_ws]
set_property -dict { PACKAGE_PIN J2   IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports mic_sd]
set_property -dict { PACKAGE_PIN G2   IOSTANDARD LVCMOS33 } [get_ports mic_lr]

## ---- MAX98357A tren Pmod JA hang duoi ----
set_property -dict { PACKAGE_PIN H1   IOSTANDARD LVCMOS33 } [get_ports amp_bclk]
set_property -dict { PACKAGE_PIN K2   IOSTANDARD LVCMOS33 } [get_ports amp_lrc]
set_property -dict { PACKAGE_PIN H2   IOSTANDARD LVCMOS33 } [get_ports amp_din]
set_property -dict { PACKAGE_PIN G3   IOSTANDARD LVCMOS33 } [get_ports amp_sd]

## ---- LCD1602 I2C 3.3V tren Pmod JB (JB1=SCL, JB2=SDA) ----
set_property -dict { PACKAGE_PIN A14  IOSTANDARD LVCMOS33 PULLUP TRUE } [get_ports lcd_scl]
set_property -dict { PACKAGE_PIN A16  IOSTANDARD LVCMOS33 PULLUP TRUE } [get_ports lcd_sda]

## ---- USB-UART (FT2232) ----
set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 } [get_ports RsTx]
set_property -dict { PACKAGE_PIN B18  IOSTANDARD LVCMOS33 } [get_ports RsRx]

## ---- 16 LED ----
set_property -dict { PACKAGE_PIN U16  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN E19  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN V19  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN W18  IOSTANDARD LVCMOS33 } [get_ports {led[4]}]
set_property -dict { PACKAGE_PIN U15  IOSTANDARD LVCMOS33 } [get_ports {led[5]}]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports {led[6]}]
set_property -dict { PACKAGE_PIN V14  IOSTANDARD LVCMOS33 } [get_ports {led[7]}]
set_property -dict { PACKAGE_PIN V13  IOSTANDARD LVCMOS33 } [get_ports {led[8]}]
set_property -dict { PACKAGE_PIN V3   IOSTANDARD LVCMOS33 } [get_ports {led[9]}]
set_property -dict { PACKAGE_PIN W3   IOSTANDARD LVCMOS33 } [get_ports {led[10]}]
set_property -dict { PACKAGE_PIN U3   IOSTANDARD LVCMOS33 } [get_ports {led[11]}]
set_property -dict { PACKAGE_PIN P3   IOSTANDARD LVCMOS33 } [get_ports {led[12]}]
set_property -dict { PACKAGE_PIN N3   IOSTANDARD LVCMOS33 } [get_ports {led[13]}]
set_property -dict { PACKAGE_PIN P1   IOSTANDARD LVCMOS33 } [get_ports {led[14]}]
set_property -dict { PACKAGE_PIN L1   IOSTANDARD LVCMOS33 } [get_ports {led[15]}]

## ---- LED 7 doan ----
set_property -dict { PACKAGE_PIN W7   IOSTANDARD LVCMOS33 } [get_ports {seg[0]}]
set_property -dict { PACKAGE_PIN W6   IOSTANDARD LVCMOS33 } [get_ports {seg[1]}]
set_property -dict { PACKAGE_PIN U8   IOSTANDARD LVCMOS33 } [get_ports {seg[2]}]
set_property -dict { PACKAGE_PIN V8   IOSTANDARD LVCMOS33 } [get_ports {seg[3]}]
set_property -dict { PACKAGE_PIN U5   IOSTANDARD LVCMOS33 } [get_ports {seg[4]}]
set_property -dict { PACKAGE_PIN V5   IOSTANDARD LVCMOS33 } [get_ports {seg[5]}]
set_property -dict { PACKAGE_PIN U7   IOSTANDARD LVCMOS33 } [get_ports {seg[6]}]
set_property -dict { PACKAGE_PIN V7   IOSTANDARD LVCMOS33 } [get_ports dp]
set_property -dict { PACKAGE_PIN U2   IOSTANDARD LVCMOS33 } [get_ports {an[0]}]
set_property -dict { PACKAGE_PIN U4   IOSTANDARD LVCMOS33 } [get_ports {an[1]}]
set_property -dict { PACKAGE_PIN V4   IOSTANDARD LVCMOS33 } [get_ports {an[2]}]
set_property -dict { PACKAGE_PIN W4   IOSTANDARD LVCMOS33 } [get_ports {an[3]}]

## ---- Timing I/O bat dong bo ----
set_false_path -from [get_ports {btnC btnU btnD btnL btnR sw[*] mic_sd lcd_scl lcd_sda RsRx}]
set_false_path -to   [get_ports {mic_sck mic_ws mic_lr amp_bclk amp_lrc amp_din amp_sd lcd_scl lcd_sda RsTx led[*] seg[*] dp an[*]}]

## ---- Cau hinh bitstream ----
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
