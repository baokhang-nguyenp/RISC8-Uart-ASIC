# =============================================================================
# Makefile  -  One-word commands for P4 Custom RISC8-UART ASIC (Sky130)
#   make tools        Build C++ helpers (asm8, signoff_summary)
#   make rom          Assemble programs/boot_echo.asm -> src/prog_rom.v
#   make sim          RTL simulation (200 MHz config)
#   make sim_jitter   RTL simulation with random clock jitter (-DJITTER)
#   make synth        Yosys synthesis (inside LibreLane tool shell)
#   make sta          OpenSTA pre-layout timing (inside tool shell)
#   make sta_jitter   OpenSTA jitter sweep experiment (inside tool shell)
#   make lec          Formal Logic Equivalence Check (Yosys)
#   make gls          Gate-level simulation (post-synth or post-PnR)
#   make flow         Full LibreLane RTL-to-GDSII run at 200 MHz (tt signoff)
#   make flow_100     Full LibreLane RTL-to-GDSII run at 100 MHz (ss signoff)
#   make summary      Signoff PASS/FAIL table for latest run (tt corner)
#   make summary_ss   Signoff PASS/FAIL table for latest run (ss corner)
# =============================================================================
CXX      ?= g++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra
FLOW     ?= librelane --dockerized

.PHONY: tools rom sim sim_jitter synth sta sta_jitter lec gls flow flow_100 summary summary_ss clean

tools: scripts/asm8 scripts/signoff_summary

scripts/asm8: scripts/asm8.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

scripts/signoff_summary: scripts/signoff_summary.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

rom: scripts/asm8
	./scripts/asm8 programs/boot_echo.asm src/prog_rom.v

sim:
	bash scripts/run_sim.sh

sim_jitter:
	bash scripts/run_sim_jitter.sh

synth:
	bash scripts/run_synth.sh

sta:
	bash scripts/run_sta.sh

sta_jitter:
	bash scripts/run_sta_jitter.sh

lec:
	bash scripts/run_lec.sh

gls:
	bash scripts/run_gls.sh

flow:
	$(FLOW) config.json

flow_100:
	$(FLOW) config_100mhz.json

summary: scripts/signoff_summary
	./scripts/signoff_summary

summary_ss: scripts/signoff_summary
	./scripts/signoff_summary $$(ls -td runs/*/ | head -1) ss

clean:
	rm -rf sim results scripts/asm8 scripts/signoff_summary
