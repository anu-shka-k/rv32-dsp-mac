// ---------------------------------------------------------------------------
// rv32_dsp_top.v  --  Phase 0 placeholder top
//
// This is an intentionally-empty elaboration stub used only to prove the
// front-end (Verilator lint / Icarus elaboration) is wired up correctly.
// The real 5-stage datapath, MAC unit, and MAC_PIPELINE / CLK_GATE parameter
// threading are added in Phase 1. Do not build logic here yet.
// ---------------------------------------------------------------------------
`default_nettype none

module rv32_dsp_top #(
    parameter MAC_PIPELINE = 0,  // 0 = single-cycle MAC, 1 = 2-stage pipelined
    parameter CLK_GATE     = 0   // 0 = free-running, 1 = clock-gated MAC/ACC
) (
    input  wire clk,
    input  wire rst_n
);

    // Phase 0: no datapath yet. Reference the parameters and ports so Verilator
    // does not flag them as unused while the design is still a stub.
    wire _unused_ok = &{1'b0, clk, rst_n, |MAC_PIPELINE, |CLK_GATE};

endmodule

`default_nettype wire
