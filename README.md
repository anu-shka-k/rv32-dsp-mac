# RV32I DSP Core with Custom Fused-MAC (SKY130 RTL-to-GDS)

A 5-stage in-order **RV32I** RISC-V core (with baseline `MUL`) extended with a
**custom fused multiply-accumulate** instruction for low-power edge DSP
(FIR/IIR, small dot products). The MAC uses a dedicated **40-bit saturating
accumulator** with **accumulator forwarding** to sustain one MAC/cycle, and is
hardened to a clean GDS on the open-source **SKY130** flow (LibreLane).

Headline deliverables:
- Single-cycle vs pipelined MAC **PPA trade study**
- Clock-gating on/off **power delta**
- Compared against a plain software `MUL+ADD` baseline

> Open-source, fresher-grade portfolio work. No tapeout claims.

## Custom instruction (`custom-0`, opcode `0x0B`, R-type)

| Mnemonic | funct3 | Operation |
|---|---|---|
| `mac.clr`      | `001` | `ACC <= 0` |
| `mac rs1,rs2`  | `000` | `ACC <= ACC + signext40(signed(rs1[15:0]) * signed(rs2[15:0]))` |
| `mac.rd rd`    | `010` | `rd <= sat32(ACC)` |

FIR tap loop: `mac.clr` → N × `mac` → `mac.rd`.

## Repo layout

```
rtl/  { core/ mac/ top/ }   Verilog RTL
tb/   { unit/ core/ cocotb/ } testbenches + Python golden model
sim/                        run scripts, waveforms
sw/                         fir.s, mac_vs_muladd.s, .insn macros
synth/  sta/                Yosys + OpenSTA scripts/reports
pd/     { config/ runs/ }   LibreLane config per variant + flow outputs
docs/                       verification_plan, bug_log, ppa_tradeoff
images/                     waveforms, layout, timing, DRC/LVS screenshots
```

## Toolchain

Front-end (native, OSS CAD Suite): Icarus Verilog, Verilator, Yosys, GTKWave,
cocotb, OpenSTA. Back-end: LibreLane `--dockerized` (SKY130 `sky130A`).

```bash
source ~/oss-cad-suite/environment          # front-end
/usr/bin/python3 -m librelane --dockerized  # back-end (system python only)
```

## Status

**Phase 0 — scaffold + environment sanity.** Repo tree created, git
initialized, LibreLane smoke test passing, empty top elaborates with clean
Verilator lint. See `CLAUDE.md` for the full phased build plan.
