# Custom RISC8-UART ASIC: RTL to Signoff on Sky130

Custom 8-bit 3-stage (`FETCH -> DECODE -> EXECUTE`) RISC microprocessor with an enhanced memory-mapped UART controller and 32-byte data RAM, taken end-to-end from Verilog RTL to signed-off GDSII layout on SkyWater 130 nm (`sky130_fd_sc_hd`) using Icarus Verilog, Yosys, OpenSTA, OpenROAD, Magic, Netgen, KLayout, and LibreLane.

---

## 1. Architecture & Custom Enhancements

```text
                  +-------------------+
  prog_rom -----> |    risc8_core     | (3-cycle FSM: FETCH -> DECODE -> EXEC)
  (256 x 16)      |  alu + regfile    |  OPA/OPB latched in DECODE for 200 MHz
                  +---------+---------+
                            | 8-bit memory-mapped bus (mem_addr[7:0])
        +-------------------+-------------------+-------------------+
        | 0x00 - 0x1F                           | 0xF0 - 0xF3       |
  +-----v-------+                         +-----v-------------------+
  |  data_ram   |                         |     Enhanced UART       |
  |  32 x 8 FF  |                         | uart_tx (8N1 + done)    |
  +-------------+                         | uart_rx (2-FF sync +    |
                                          |          framing_err)   |
                                          +-------------------------+
```

### Key Hardware Enhancements Over Baseline
1. **Doubled Data RAM (`0x00–0x1F`):** Expanded from `16 x 8-bit` to `32 x 8-bit` (`addr[4:0]`) without altering the 16-bit RISC8 instruction set; verified in firmware via upper-RAM store/readback at `0x1A`.
2. **UART RX Framing-Error & Overrun Protection (`0xF1`, `0xF2`):** `uart_rx` samples the STOP bit at mid-bit through a 2-FF synchronizer (`rx_meta -> rx_sync`). A corrupted `STOP=0` frame raises `rx_framing_err` (`0xF1[3]`) while suppressing `rx_valid` (`0xF1[1]`) so invalid bytes never enter software. A subsequent valid read of `0xF2` clears `rx_valid`, `rx_overrun` (`0xF1[2]`), and `rx_framing_err`.
3. **Hardware TX Frame Counter (`0xF3`):** `uart_tx` emits a single-cycle `done` pulse on STOP-bit completion into an 8-bit wraparound `tx_count` register readable at `0xF3`. Querying `?` returns the transmitted byte count (`0x07`).

### Memory Map

| Address | Access | Description |
| :--- | :--- | :--- |
| `0x00 – 0x1F` | R/W | 32-byte flip-flop Data RAM |
| `0xF0` | W | `UART_TX`: write byte to transmit |
| `0xF1` | R | `UART_STATUS`: `{4'b0000, rx_framing_err, rx_overrun, rx_valid, tx_busy}` |
| `0xF2` | R | `UART_RX`: received byte (clears `rx_valid`, `rx_overrun`, `rx_framing_err`) |
| `0xF3` | R | `TX_COUNT`: 8-bit wraparound count of completed UART TX frames |

---

## 2. Verified Signoff Results (200 MHz `tt` vs. 100 MHz `ss`)

| Metric | Custom 200 MHz (`config.json`) | Custom 100 MHz (`config_100mhz.json`) | Target |
| :--- | :---: | :---: | :---: |
| **Clock Period / `CLKS_PER_BIT`** | `5.0 ns` / `1736` (`115,200` baud) | `10.0 ns` / `868` (`115,200` baud) | — |
| **Pre-PnR Synthesis Cells / Area** | `1,586` cells / `19,347.3 µm²` | — | 0 latches |
| **Formal LEC (Yosys `equiv_status`)** | `446 / 446` proven (`0` unproven) | — | `LEC PASSED` |
| **Pre-PnR OpenSTA (`tt` 25 °C, 1.8 V)** | Setup `+0.580 ns`, Hold `+0.115 ns` | — | `>= 0 ns` |
| **Post-PnR Setup WNS / TNS (`tt`)** | **`+0.238 ns`** / `0.000 ns` | **`+5.854 ns`** / `0.000 ns` | `>= 0 ns` |
| **Post-PnR Setup WNS (`ss` 100 °C, 1.6 V)** | `-4.120 ns` *(FAIL — expected)* | **`+2.022 ns`** (`0.000 ns` TNS) | `>= 0 ns` |
| **Post-PnR Hold WNS (`tt` / `ss` / `ff`)** | `+0.329` / `+0.253` / `+0.117 ns` | `+0.294` / `+0.875` / `+0.094 ns` | `>= 0 ns` |
| **Post-PnR Real Clock Skew** | **`0.033 ns`** (`tt`) | **`0.039 ns`** (`ss`), `0.025 ns` (`tt`) | `<= 0.100 ns` |
| **Routing / Magic / KLayout DRC** | `0 / 0 / 0` | `0 / 0 / 0` | `0` |
| **Netgen LVS / Antenna Violations** | `0 / 0` | `0 / 0` | `0` |
| **Instances / Utilization** | `5,128` / `83.0%` | `9,086` / `66.6%` | — |
| **Core Area / Die Size** | `37,577.3 µm²` / `205.96 × 216.68 µm` | `53,495.1 µm²` / `242.49 × 253.21 µm` | — |
| **Total Power (`tt`)** | `7.54 mW` (`0.00754 W`) | `3.96 mW` (`0.00396 W`, **`-47.5%`**) | — |

### Timing & Engineering Notes
- **Why `DECODE` latches `opa`/`opb`:** Registering operands between `DECODE` and `EXEC` breaks the combined path (`instruction decode -> regfile read -> ALU / branch -> writeback`) across two clock cycles so the 200 MHz `tt` corner closes cleanly (`+0.238 ns` post-route setup slack).
- **Jitter Tolerance (`reports/sta_jitter.rpt`):** RTL simulation with `±0.3 ns` random clock jitter (`-DJITTER`, periods `4.409–5.596 ns`) still prints `TEST PASSED` because functional simulation ignores physical gate delays; OpenSTA uncertainty sweeps prove setup passes up to `0.75 ns` (`+0.080 ns`) and hold passes up to `0.35 ns` (`+0.015 ns`).
- **Real Clock Skew vs. OpenSTA Report:** LibreLane 3.0's `clock__skew__worst_setup` adds the `0.25 ns` SDC `clock_uncertainty` into the reported skew (`~0.28 ns`). [`scripts/signoff_summary.cpp`](scripts/signoff_summary.cpp) extracts the physical CTS skew `|source_latency - target_latency|` directly from `skew.max.rpt`, confirming real skews of `0.033 ns` (200 MHz `tt`) and `0.039 ns` (100 MHz `ss`).

---

## 3. DFT & Chip Recall Analysis (D53)

- **Stuck-at Fault Model, Scan Chains & ATPG:** This tapeout does not yet insert scan chains. For production silicon, flip-flops (`445` registers in this design) are stitched into serial scan chains (`SE`, `SI`, `SO` via muxed DFFs such as `sky130_fd_sc_hd__sdfxtp`) so ATPG tools achieve high single stuck-at (`SA0`/`SA1`) fault coverage with minimal test patterns.
- **Manufacturing Defect vs. Design Bug (Recall Case Study):**
  - *Manufacturing test escape (DFT scope):* Wafer probe misses a physical bridge/open defect due to insufficient ATPG coverage, causing latent field failures.
  - *Functional/architectural design bug (not caught by stuck-at ATPG):* e.g., **Intel Pentium FDIV (1994)** lookup-table omission or **Intel 6-series Cougar Point (2011)** transistor reliability degradation — both require RTL/circuit verification or burn-in/aging signoff rather than structural scan testing.

---

## 4. Repository Layout

```text
p4-risc8-uart-asic/
├── Makefile                    # One-word targets (tools, rom, sim, synth, sta, lec, gls, flow, flow_100, summary)
├── config.json                 # LibreLane 200 MHz configuration (tt signoff)
├── config_100mhz.json          # LibreLane 100 MHz configuration (ss signoff, DELAY 4, CLK_100MHZ)
├── constraints/
│   ├── risc8_uart.sdc          # 5.0 ns clock, 0.25 ns uncertainty, inv_2 driver, 0.0334 pF load
│   └── risc8_uart_100mhz.sdc   # 10.0 ns clock constraint for slow-corner closure
├── programs/
│   └── boot_echo.asm           # Assembly source for boot banner, echo, TX_COUNT query
├── src/                        # Synthesizable Verilog-2005 RTL (8 modules)
├── tb/
│   └── tb_risc8_uart.v         # Self-checking testbench (boot, 0x1A RAM, framing-error inject, TX_COUNT)
├── scripts/
│   ├── asm8.cpp                # Two-pass RISC8 assembler (generates src/prog_rom.v)
│   ├── signoff_summary.cpp     # C++17 signoff checker + real CTS skew extractor
│   ├── run_sim.sh / run_sim_jitter.sh
│   ├── run_synth.sh / run_sta.sh / run_sta_jitter.sh / sta.tcl / sta_jitter.tcl
│   └── run_lec.sh / run_gls.sh
├── reports/                    # Synthesis, STA, Jitter, LEC, Simulation & Signoff reports
├── reference/
│   ├── synth_stat.txt / sta_presynth.rpt / lec_status.txt
│   ├── layout/                 # 200 MHz GDSII (5.5 MB), metrics.json, render & signoff summary
│   └── layout_100mhz/          # 100 MHz ss-clean GDSII (5.9 MB), metrics.json, render & signoff summary
├── schematics/                 # Yosys/netlistsvg RTL schematic PNGs
├── saved_sims/                 # Archived RTL simulation log
└── saved_waves/                # Archived compact VCD waveform (tb_risc8_uart.vcd)
```

---

## 5. Reproduction & Verification Commands (WSL Ubuntu)

```bash
# 1. Build C++ assembler & signoff helper, re-verify generated ROM, and run RTL simulations
make tools
make rom
make sim
make sim_jitter

# 2. Synthesis, Pre-STA, Jitter Sweep, LEC, and GLS (inside: librelane --dockerized)
make synth
make sta
make sta_jitter
make lec
make gls

# 3. Full LibreLane RTL-to-GDSII flows & signoff checks (venv active, Docker running)
make flow          # 200 MHz tt signoff
make flow_100      # 100 MHz ss signoff
make summary       # check latest run at tt corner
```

---

## 6. Next Steps (Phase 5 Preview)
- Expand into the **Phase 5 AMBA SoC** (`p5-risc8-axi-soc`): upgrade the CPU to a 5-stage pipeline (`risc8_pipe`) driving an **AXI4-Lite** interconnect (`RAM`, `SAR ADC`, `GP Timer`) and an **AXI4-Lite-to-APB bridge** carrying forward this enhanced UART (`framing_err`, `rx_overrun`, `tx_count`) alongside atomic APB GPIO.
- Add scan-chain insertion (`RUN_SCAN_INSERTION`) prior to tapeout signoff.
