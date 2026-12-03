## zybo_z7_10.xdc - FPGA slot machine
## Pins taken from the official Digilent Zybo-Z7-Master.xdc
## (github.com/Digilent/digilent-xdc). Pmod JB is Zybo Z7-20 only, so the
## LCD uses Pmod JC (standard Pmod, bank 34, 3.3 V).

## 125 MHz system clock
set_property -dict { PACKAGE_PIN K17   IOSTANDARD LVCMOS33 } [get_ports { sysclk }]; #IO_L12P_T1_MRCC_35 Sch=sysclk
create_clock -add -name sys_clk_pin -period 8.00 -waveform {0 4} [get_ports { sysclk }];

## Buttons (active high on the Zybo Z7)
set_property -dict { PACKAGE_PIN K18   IOSTANDARD LVCMOS33 } [get_ports { btn[0] }]; #IO_L12N_T1_MRCC_35 Sch=btn[0]  SPIN
set_property -dict { PACKAGE_PIN P16   IOSTANDARD LVCMOS33 } [get_ports { btn[1] }]; #IO_L24N_T3_34 Sch=btn[1]       MODE

## LEDs (status)
set_property -dict { PACKAGE_PIN M14   IOSTANDARD LVCMOS33 } [get_ports { led[0] }]; #IO_L23P_T3_35 Sch=led[0]
set_property -dict { PACKAGE_PIN M15   IOSTANDARD LVCMOS33 } [get_ports { led[1] }]; #IO_L23N_T3_35 Sch=led[1]
set_property -dict { PACKAGE_PIN G14   IOSTANDARD LVCMOS33 } [get_ports { led[2] }]; #IO_0_35 Sch=led[2]
set_property -dict { PACKAGE_PIN D18   IOSTANDARD LVCMOS33 } [get_ports { led[3] }]; #IO_L3N_T0_DQS_AD1N_35 Sch=led[3]

## 1.8" ST7735S LCD on Pmod JC (top row: JC1..JC4)
##   JC1 = jc[0] V15  -> CS
##   JC2 = jc[1] W15  -> SDA / MOSI
##   JC3 = jc[2] T11  -> A0 / DC
##   JC4 = jc[3] T10  -> SCK
##   JC7 = jc[4] W14  -> RESET
set_property -dict { PACKAGE_PIN V15   IOSTANDARD LVCMOS33 } [get_ports { lcd_cs_n  }]; #IO_L10P_T1_34 Sch=jc_p[1]
set_property -dict { PACKAGE_PIN W15   IOSTANDARD LVCMOS33 } [get_ports { lcd_mosi  }]; #IO_L10N_T1_34 Sch=jc_n[1]
set_property -dict { PACKAGE_PIN T11   IOSTANDARD LVCMOS33 } [get_ports { lcd_dc    }]; #IO_L1P_T0_34 Sch=jc_p[2]
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { lcd_sck   }]; #IO_L1N_T0_34 Sch=jc_n[2]
set_property -dict { PACKAGE_PIN W14   IOSTANDARD LVCMOS33 } [get_ports { lcd_rst_n }]; #IO_L8P_T1_34 Sch=jc_p[3]

## Buttons are asynchronous (synchronised in button_debounce); LCD outputs
## are slow (12.5 MHz SPI generated from registers), so no I/O timing paths.
set_false_path -from [get_ports { btn[*] }]
set_false_path -to   [get_ports { led[*] lcd_* }]

