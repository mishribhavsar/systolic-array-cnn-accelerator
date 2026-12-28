# 8×8 Systolic Array CNN Accelerator

An 8×8 weight stationary INT8 systolic array in Verilog for CNN inference on a Zynq-7000 (XC7Z020). Bias, activation, quantisation and max pooling are fused into the output path so the partial sums do not go back to memory between these steps.

| Result | Value |
|---|---|
| Cycles per 8×8 tile | 54 against 95 for the unfused baseline (1.76×) |
| Intermediate SRAM transactions per tile | 0 against 64 |
| Core tests | 26 of 26 passed with 4,892 checks |
| Timing at 100 MHz | Met with WNS of +0.898 ns |
| Utilisation | 18% LUT, 6% BRAM, 0 DSP |
| Power estimate | 0.176 W |

## Architecture

<img src="docs/images/architecture.png" alt="Architecture" width="480">

The weights are loaded first and stay inside the processing elements. The activations are skewed by one cycle per row and move from left to right while the partial sums move down. The output collector lines up the results again and sends each row through the post processing pipeline.

Each processing element does one INT8 MAC. When the activation is zero the MAC is skipped and the partial sum passes through. This is the RTL schematic of one processing element from Yosys.

![RTL schematic of the processing element](docs/images/pe_rtl_schematic.png)

| Post processing stage | Operation |
|---|---|
| Bias | 32-bit add with saturation |
| Activation | Bypass, ReLU or Leaky ReLU |
| Quantise | Right shift by 0 to 15 and saturate to 16 bits |
| Max pool | Optional 2×2 with stride 2 |

Each stage takes one cycle. The waveform shows the valid signal moving through the stages while the 8 output rows are written.

![Post processing waveform](docs/images/waveform_post_processing.png)

### Controller

The controller has 6 states. The busy counter reads 54 cycles for one tile. From the start pulse to `done` at the pins it is 56 cycles.

### Memory

| Memory | Size |
|---|---|
| Weight BRAM | 2 banks of 256 × 64 bit |
| Activation BRAM | 2 banks of 256 × 64 bit |
| Bias BRAM | 256 × 256 bit |
| Output BRAM | 256 × 128 bit |

The controller does not switch the banks yet so loading and compute do not overlap.

### Configuration registers

| Address | Name | Function |
|---|---|---|
| 0 | `START` | Write 1 to start |
| 1 to 3 | `MATRIX_M/K/N_SIZE` | Stored only. Each run computes one 8×8 tile |
| 4 | `ACTIVATION_MODE` | 0 bypass, 1 ReLU, 2 Leaky ReLU |
| 5 | `POOLING_ENABLE` | Enables max pooling |
| 6 | `QUANTIZE_SHIFT` | Right shift before saturation |
| 7 | `LEAKY_SHIFT` | Slope is 2^-shift |
| 8 | `BIAS_BASE_ADDR` | First bias row |
| 9 | `PERF_TOTAL_CYCLES` | Busy cycles |
| 10 and 11 | `PERF_SRAM_RD/WR` | Intermediate SRAM reads and writes |
| 12 | `PERF_COMPUTE_CYCLES` | Compute cycles |
| 13 | `PERF_STALL_CYCLES` | Stall cycles |
| 14 | `PERF_ZERO_SKIP` | Cycles with at least one zero activation |

## Verification

There are three self checking testbenches.

| Testbench | What it checks |
|---|---|
| `tb_systolic_nmu_wrapper` | 26 tests of the core against a reference model |
| `tb_ab_comparison` | Fused design against the unfused baseline |
| `tb_axi_nmu` | Complete run through the AXI wrapper |

The 26 tests cover random signed data, saturation, bias, both activations, quantisation shifts, pooling, sparse inputs, back to back runs and reset in the middle of a run. This is the end of the simulation log.

```
 SUMMARY
   Tests passed : 26 / 26
   Checks       : 4892
   Errors       : 0
```

### Fused against unfused

The baseline uses the same array but writes the partial sums to SRAM and then runs the four post processing steps one after another. Both designs give bit exact output.

| One 8×8 tile | Baseline | Fused |
|---|---|---|
| Busy cycles | 95 | 54 |
| Intermediate SRAM reads | 32 | 0 |
| Intermediate SRAM writes | 32 | 0 |
| Compute cycles | 23 | 23 |

Both designs start together in this waveform. The cycle counter stops at 54 for the fused design and at 95 for the baseline. Signals starting with `nmu` are the fused design and `bl` is the baseline.

![Fused and baseline waveform](docs/images/waveform_fused_vs_baseline.png)

## FPGA implementation

Synthesised and implemented in Vivado 2024.2 for `xc7z020clg400-1` with a 100 MHz clock and Pblock floorplanning.

![Floorplan](docs/images/vivado_floorplan_pblocks.png)

![Timing summary](docs/images/vivado_timing_summary.png)

![Utilisation](docs/images/vivado_utilization.png)

The 64 multipliers are built from LUTs so no DSP slices are used.

![Power](docs/images/vivado_power.png)

This is a vectorless estimate and Vivado gives it low confidence.

## Zynq integration

The AXI wrapper has an AXI4-Lite port for control and AXI4-Stream ports for data. It is connected to the Zynq PS through an AXI DMA in a Vivado block design.

![Block design](docs/images/vivado_zynq_block_design.png)

The wrapper is verified in simulation. The full system has not been run on the board yet and these parts are still left.

- The AXI DMA does not drive `tuser` so the data type has to be sent another way
- `irq_done` is not connected to the PS and the driver polls the status register
- The C driver sets the registers and reads the counters but has no DMA calls yet

## How to run

```bash
iverilog -g2012 -s tb_systolic_nmu_wrapper -o sim.vvp rtl/*.v tb/tb_systolic_nmu_wrapper.v
vvp sim.vvp

iverilog -g2012 -s tb_ab_comparison -o ab.vvp rtl/*.v tb/tb_ab_comparison.v
vvp ab.vvp

iverilog -g2012 -s tb_axi_nmu -o axi.vvp rtl/*.v tb/tb_axi_nmu.v
vvp axi.vvp
```

To create the Vivado project

```bash
vivado -mode batch -source vivado_create_project.tcl
```

## Folders

| Folder | Contents |
|---|---|
| `rtl` | Verilog source |
| `tb` | Testbenches |
| `constraints` | Clock, I/O and Pblock constraints |
| `drivers` | Bare metal C driver |
| `vivado_bd` | Zynq block design |
| `experimental` | Dual tile version and an AXI wrapper for the baseline. Both are unfinished |

In the code NMU means near memory unit. NMU-In is the input buffers and NMU-Out is the post processing with the output buffer.
