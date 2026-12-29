## Timing & Pin Constraints for Systolic Array with NMU
## Target FPGA Zynq-7000 XC7Z020 (xc7z020clg400-1)
## Top module systolic_nmu_top_wrapper (pin locations not assigned)


## 100 MHz clock
create_clock -period 10.000 -name clk -waveform {0.000 5.000} [get_ports clk]

## Clock uncertainty
set_clock_uncertainty 0.200 [get_clocks clk]

## reset is asynchronous
set_false_path -from [get_ports rst_n]

## Input Delay Constraints (excluding clock port)
set_input_delay -clock [get_clocks clk] -max 1.500 [get_ports {serial_in serial_in_valid serial_out_load}]
set_input_delay -clock [get_clocks clk] -min 0.500 [get_ports {serial_in serial_in_valid serial_out_load}]

## Output Delay Constraints
set_output_delay -clock [get_clocks clk] -max 1.500 [get_ports serial_out]
set_output_delay -clock [get_clocks clk] -min 0.500 [get_ports serial_out]

## Status Outputs that rarely change
## done, busy, output_valid, output_count stay asserted across multiple clock cycles.
set_false_path -to [get_ports {busy done output_valid output_count[*]}]

## output register in the IOB
set_property IOB TRUE [get_ports serial_out]
