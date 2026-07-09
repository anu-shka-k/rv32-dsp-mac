# PPA Trade Study

Filled in during Phase 9. Variants per CLAUDE.md §7.

| Variant | MAC_PIPELINE | CLK_GATE | Area (µm²) | Cells | fMAX (MHz) | Total power (mW) | Critical path |
|---------|:---:|:---:|---|---|---|---|---|
| A (single-cycle)          | 0 | 0 | _tbd_ | | | | |
| B (single-cycle + gating) | 0 | 1 | _tbd_ | | | | |
| C (pipelined)             | 1 | 0 | _tbd_ | | | | |
| D (pipelined + gating)    | 1 | 1 | _tbd_ | | | | |
| Ref (SW MUL+ADD)          | – | – | _tbd_ | | | | |

Method: fixed `FP_CORE_UTIL` / `PL_TARGET_DENSITY` for the main comparison;
sweep `CLOCK_PERIOD` loose→failing to find max fMAX per variant.
