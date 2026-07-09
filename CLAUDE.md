# RV32I DSP Core with Custom Fused-MAC (SKY130 RTL-to-GDS)

> Purpose: this file bootstraps a fresh Claude Code session with full project
> context. Read it top-to-bottom before writing any code. It is the single
> source of truth; if anything here conflicts with an assumption, this wins.

---

## 0. How to use this file

- **Build strictly top-down and phase-by-phase** (Section 10). Do not skip ahead.
- **Do not build the whole thing at once.** Each phase has explicit exit criteria; do not advance until they pass.
- After each passing phase: commit to git, and save any reports/screenshots (they are portfolio deliverables, not throwaways).
- When stuck, reduce the task to the smallest executable step and get that green first.
- Keep the working style to-the-point and technically deep; the user is a fresher electronics engineer who understands the design intent.

---

## 1. Project summary

A 5-stage in-order RV32I RISC-V core (M-flavoured: `MUL` included as a baseline)
with a **custom fused multiply-accumulate instruction** aimed at low-power edge
DSP workloads (FIR/IIR filtering, small dot-product inference). The MAC uses a
**dedicated 40-bit saturating accumulator** and **accumulator forwarding** to
sustain one MAC/cycle. The core is hardened to a clean GDS on the open-source
SKY130 flow, and the headline result is a **single-cycle vs pipelined MAC PPA
trade study** plus a **clock-gating on/off power delta**, compared against a
plain software `MUL+ADD` baseline. The datapath is structured so MAC lanes can
be replicated later (SIMD) — that is *future work*, not in scope now.

## 2. Profile and constraints

- Fresher electronics engineer; targets India VLSI entry roles + MS portfolio. Primary role targets: Physical Design and FPGA.
- **Open-source tools only.** No Cadence/Synopsys/Mentor.
- **Prefer LibreLane over OpenLane** for all new RTL-to-GDS work. OpenLane only for reading legacy tutorials.
- Host: Windows + VirtualBox VM (Ubuntu 22.04). VM: 8 GB RAM, 4 CPUs, ~65 GB disk. Docker acceptable.
- Timeline: 4–8 weeks. Every task must produce a GitHub/job artifact.

## 3. Locked design decisions (do not re-litigate)

| Decision | Choice | Reason |
|---|---|---|
| Base ISA | RV32I + `MUL` | `MUL` gives the software `MUL+ADD` baseline to compare the custom MAC against. No `DIV`/`REM`. |
| Custom op space | `custom-0`, opcode `0x0B`, R-type | Reserved RISC-V custom encoding; no collision with standard ISA. |
| Accumulator | Dedicated 40-bit register (`ACC`) | Avoids a 3rd register-file read port (large area/power in a read-every-cycle structure); clock-gates cleanly; per-lane ACC later. |
| Operands | Signed 16-bit: `rs1[15:0]` × `rs2[15:0]`, Q1.15 | Smallest multiplier = easiest timing closure; DSP-authentic; packed dual-16 sets up SIMD lanes. |
| Product | 32-bit (Q2.30) | Full-precision signed 16×16. |
| Accumulator width | 40-bit (8 guard bits) | DSP-standard headroom; makes saturation events realistic/testable. |
| Saturation | Clamp on `mac.rd` readout to signed 32-bit `[-2^31, 2^31-1]` | Saturating arithmetic is the high-value corner-case feature. |
| Memory | Behavioural in sim; **external / blackboxed** for PD | Core-logic-only hardening keeps GDS feasibility high (no OpenRAM). |
| Verification | cocotb Python golden model + Verilog self-checking TB | Right-sized and open-source; UVM is out of scope (no open-source UVM support, and overkill for one block). |
| Branch resolution | In ID stage | 1-cycle branch penalty. |
| PPA experiment | `MAC_PIPELINE` {0,1} × `CLK_GATE` {0,1} + software `MUL+ADD` reference | Single-cycle vs pipelined fMAX/area/power; gating power delta. |

## 4. Custom instruction ISA (opcode `0x0B`, R-type)

R-type layout: `funct7[31:25] | rs2[24:20] | rs1[19:15] | funct3[14:12] | rd[11:7] | opcode[6:0]`.

| Mnemonic | funct3 | funct7 | Operation | Writes GPR? |
|---|---|---|---|---|
| `mac.clr` | `001` | `0000000` | `ACC <= 0` | no |
| `mac rs1,rs2` | `000` | `0000000` | `ACC <= ACC + signext40(signed(rs1[15:0]) * signed(rs2[15:0]))` | no |
| `mac.rd rd` | `010` | `0000000` | `rd <= sat32(ACC)` | yes (normal WB path) |

- `funct7` reserved for future use (lane select, rounding).
- `mac`/`mac.clr` touch only `ACC` → they add **no** GPR hazards.
- Only `mac.rd` writes the register file, through the existing writeback mux.
- FIR tap loop = `mac.clr` → N × `mac` → `mac.rd`.
- Assembler: no stock toolchain support — use `.insn` directives or inline-asm macros; document them in `sw/`.

## 5. Architecture summary

Standard 5-stage pipeline; the MAC unit hangs off EX and owns the accumulator.

```
   IF ──► ID ──► EX ──► MEM ──► WB ──(writeback)──► regfile
                 │
                 ▼ packed 16-bit ops
        ┌──────────────── MAC unit (custom-0, clock-gated) ────────────────┐
        │  16×16 signed mul  ──(acc +=)──►  ACC (40-bit)  ──►  saturate 32b │
        │        (1-cyc | 2-stage)              ▲                   │        │
        │                                       └── acc fwd ───────┘        │
        └──────────────────────────────────────────────────────────────────┘
                                                       │ mac.rd → rd (to WB)
```

- Arrows between stages = pipeline-register boundaries.
- Pipelined variant: multiplier is 2 stages (partial-product compress → final add), initiation interval 1, latency 2; accumulator forwarding keeps 1 MAC/cycle at steady state.
- Single-cycle variant: multiply + accumulate combinational in EX (long path, lower fMAX).
- Clock gating: gate mul + `ACC` when no MAC-class op is in flight / pipe not draining.

## 6. Verification strategy

Golden model in Python (cocotb): `acc += int16(a)*int16(b)`, clamp on read.

Tiers:
1. **MAC unit (isolation):** directed + random vectors vs golden model. Corner cases: `mac.clr` reset; Q1.15 edges (`0x7FFF`, `0x8000`, and `0x8000×0x8000 = +1.0`); guard-bit / saturation (drive enough same-sign products past 32-bit range → confirm `mac.rd` saturates and does **not** wrap); back-to-back `mac` (accumulator forwarding correctness, including the 2-cycle latency of the pipelined multiplier).
2. **Pipeline (core):** RAW forwarding, load-use stall, branch flush (taken/not-taken), `mac.rd`→dependent-ALU forwarding; interleave MAC with standard ops and confirm GPRs untouched by `mac`/`mac.clr`.
3. **System (application):** 8-tap FIR via the MAC loop; compare against a Python reference AND against the pure `MUL+ADD` software version (identical results ⇒ correct; fewer instructions/cycles ⇒ the PPA story).

Log every bug in `docs/bug_log.md`. Verilator lint must stay clean.

## 7. PPA experiment matrix

| Variant | `MAC_PIPELINE` | `CLK_GATE` | Purpose |
|---|---|---|---|
| A | 0 | 0 | single-cycle baseline |
| B | 0 | 1 | single-cycle + gating (power delta) |
| C | 1 | 0 | pipelined (fMAX headline) |
| D | 1 | 1 | pipelined + gating (best case) |
| Ref | n/a | n/a | RV32I+MUL, software `MUL+ADD`, no custom op |

For A–D: sweep `CLOCK_PERIOD` from loose to failing to find max fMAX. Keep
`FP_CORE_UTIL` and `PL_TARGET_DENSITY` fixed for the main comparison; optional
secondary utilisation sweep on the winner. Assemble a trade table:
variant | area (µm²) | cell count | fMAX (MHz) | total power (mW) | critical path.

## 8. Environment and toolchain (verified working — respect the gotchas)

Two-tier: native front-end + Dockerized LibreLane back-end.

Front-end (native, via OSS CAD Suite unless noted): Icarus Verilog 14.0,
Verilator 5.049, Yosys 0.66+, GTKWave 3.4.0 (apt), cocotb 2.0.1 (pip, system
Python), OpenSTA (bundled), Magic 8.3.105 (apt), KLayout (apt).

Back-end (Docker): LibreLane 3.0.4 (pip, system Python), image
`ghcr.io/librelane/librelane:3.0.4`, SKY130 PDK `sky130A` via `ciel`. Netgen (LVS)
runs **inside** the container, not natively.

Key commands:

```bash
# Front-end: always source OSS CAD Suite first
source ~/oss-cad-suite/environment
iverilog -g2012 -o sim.out design.v tb.v && vvp sim.out
gtkwave dump.vcd
yosys -p "read_verilog design.v; synth; stat"

# Back-end: run LibreLane with the SYSTEM python explicitly
/usr/bin/python3 -m librelane --dockerized <config.json>
# Verify whole stack:
/usr/bin/python3 -m librelane --dockerized --smoke-test   # expect "Smoke test passed."
```

**Critical gotchas (do not rediscover):**
- OSS CAD Suite **hijacks `python3`** → always invoke LibreLane with `/usr/bin/python3`, or it "won't be found".
- Native (non-dockerized) LibreLane hits a **pyosys mismatch** (`Option 'y' does not exist`) → always use `--dockerized` (version-locked).
- Missing `python3-tk` → `ModuleNotFoundError: tkinter`. Install `python3-tk`.
- apt Yosys/Verilator are too old for LibreLane → use OSS CAD Suite nightly, do not build from source (OOM freeze on the VM).
- Docker image pull needs the full 8 GB VM RAM or the GUI freezes.
- KLayout Wayland crash is cosmetic → launch with a file or `QT_QPA_PLATFORM=xcb`.

## 9. Repo structure

```
rv32-dsp-mac/
├── rtl/
│   ├── core/   # pc, ifetch, decode, imm_gen, regfile, alu, branch_unit,
│   │           # control, hazard_detect, forward_unit, pipeline_regs
│   ├── mac/    # mac_unit, mul16_comb, mul16_pipe2, acc_sat, clkgate
│   └── top/    # rv32_dsp_top.v  (params: MAC_PIPELINE, CLK_GATE)
├── tb/  { unit/  core/  cocotb/ }
├── sim/                 # run scripts, vcd
├── sw/                  # fir.s, mac_vs_muladd.s, .insn macros, hex gen
├── synth/  sta/         # yosys scripts+stats, openSTA scripts+reports
├── pd/  { config/  runs/ }   # librelane json per variant + flow outputs
├── docs/                # this file, verification_plan.md, bug_log.md, ppa_tradeoff.md
├── images/              # waveforms, layout, timing, DRC/LVS screenshots
└── README.md
```

## 10. Build plan — top-down, phase by phase (each gate must pass before advancing)

**Phase 0 — Scaffold + environment sanity.** Create the repo tree; init git;
confirm the flow works end-to-end. Exit: `--smoke-test` prints "Smoke test
passed."; empty top elaborates and Verilator lint is clean.

**Phase 1 — Top skeleton.** `rv32_dsp_top.v` with parameters `MAC_PIPELINE` and
`CLK_GATE` threaded through; stubbed stages + pipeline registers; memory as
top-level ports (external). Exit: Verilator lint clean, elaborates.

**Phase 2 — Base RV32I datapath (no MAC).** decode, regfile, ALU, imm-gen,
branch-in-ID, hazard detect, forwarding. Exit: runs simple RV32I test programs
correctly in Icarus; RAW/load-use/branch hazards verified.

**Phase 3 — MAC unit, single-cycle only, in isolation.** `mul16_comb`,
`acc_sat` (40-bit accumulate + 32-bit saturating readout), `mac_unit` wrapper.
Verify against cocotb golden model incl. all saturation/sign/edge cases. Exit:
every MAC unit corner case passes. **Do not build the pipelined multiplier yet.**

**Phase 4 — Integrate MAC + custom decode + accumulator forwarding.** Add
`custom-0` decode (`mac`/`mac.clr`/`mac.rd`) in EX; wire ACC forwarding. Verify
8-tap FIR vs Python reference AND vs software `MUL+ADD`. Exit: FIR matches both;
back-to-back `mac` sustains 1/cycle.

**Phase 5 — Synthesis (Yosys), single-cycle config.** Map to SKY130 cells; read
`stat` (area, cells); resolve warnings. Exit: clean synth, netlist stat saved.

**Phase 6 — STA (OpenSTA).** Timing on the synthesized netlist; identify fMAX and
critical path. Exit: timing report saved, critical path understood.

**Phase 7 — RTL-to-GDS (LibreLane), single-cycle config.** Harden core logic;
memory left as top-level I/O. Exit: DRC clean, LVS clean, GDS produced, reports +
layout screenshots saved.

**Phase 8 — Pipelined MAC variant.** Swap in `mul16_pipe2` (2-stage); re-verify
forwarding gives correct sums under 2-cycle latency; re-run synth → STA → GDS.
Exit: pipelined variant clean through GDS.

**Phase 9 — Clock-gating + full PPA sweep.** Run variants A–D + software `MUL+ADD`
reference; sweep `CLOCK_PERIOD` for max fMAX each; collect area/fMAX/power.
Exit: `docs/ppa_tradeoff.md` trade table + chart assembled.

**Phase 10 — Job packaging.** README, screenshots, resume bullets, LinkedIn post,
interview Q&A. Exit: portfolio-ready repo.

## 11. Working rules for the agent

- One phase at a time; verify before advancing; commit after each green phase.
- Single-cycle MAC before pipelined MAC. Always.
- Memory stays external (top-level ports). No OpenRAM / no SRAM macros.
- LibreLane `--dockerized` only; front-end via OSS CAD Suite; LibreLane via `/usr/bin/python3`.
- Save reports/screenshots as you produce them — they are deliverables.
- Job artifacts stay honest and fresher-grade: no tapeout claims, no "industry-level"/"expert" unless justified. Frame as open-source RTL-to-GDS portfolio work.
- If a phase's exit criteria can't be met, stop and reduce to the smallest failing step; don't paper over it by moving on.

## 12. Current status

Design is **fully locked** (Sections 3–7). **No RTL written yet.** Environment is
verified working (LibreLane smoke test passed). Next work item is Phase 0/1.

## 13. Next 3 actions

1. Phase 0: scaffold the repo tree (Section 9), `git init`, and re-run the
   LibreLane `--smoke-test` to reconfirm the flow before writing RTL.
2. Phase 1: write `rv32_dsp_top.v` with `MAC_PIPELINE`/`CLK_GATE` params and
   stubbed stages + pipeline registers; get a clean Verilator lint.
3. Phase 2: build the base RV32I datapath (no MAC) and get a simple test program
   executing correctly in Icarus before touching the MAC unit.
