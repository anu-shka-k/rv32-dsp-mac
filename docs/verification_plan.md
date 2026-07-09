# Verification Plan

Right-sized, open-source verification (per CLAUDE.md §6). Golden model in Python
(cocotb); Verilog self-checking TBs for directed cases. Verilator lint stays
clean throughout.

## Golden model
`acc += int16(a) * int16(b)`, clamp to signed 32-bit on `mac.rd` readout.

## Tier 1 — MAC unit (isolation)
Directed + random vectors vs golden model.
- [ ] `mac.clr` resets ACC
- [ ] Q1.15 edges: `0x7FFF`, `0x8000`, `0x8000 × 0x8000 = +1.0`
- [ ] Guard-bit / saturation: drive same-sign products past 32-bit range;
      confirm `mac.rd` saturates and does **not** wrap
- [ ] Back-to-back `mac` (accumulator forwarding), incl. 2-cycle pipelined latency

## Tier 2 — Pipeline (core)
- [ ] RAW forwarding
- [ ] Load-use stall
- [ ] Branch flush (taken / not-taken)
- [ ] `mac.rd` → dependent-ALU forwarding
- [ ] Interleave MAC with standard ops; GPRs untouched by `mac` / `mac.clr`

## Tier 3 — System (application)
- [ ] 8-tap FIR via MAC loop vs Python reference
- [ ] Same FIR vs pure software `MUL+ADD` (identical result ⇒ correct;
      fewer instructions/cycles ⇒ the PPA story)
