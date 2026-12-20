# Design and Implementation of a Parameterized Network-on-Chip with Duato-Based Adaptive Routing
<img width="2064" height="512" alt="CDAC_G5" src="https://github.com/user-attachments/assets/79616699-ae90-4198-a57d-12d0df149440" />



A parameterized 2-D mesh Network-on-Chip (NoC) router in SystemVerilog. Each router has five ports (North, East, South, West, Local) and four virtual channels (VCs) per input port. Routing is **Duato-based adaptive**: VC0 is an XY escape channel that keeps the network deadlock-free, and VC1 to VC3 route adaptively over minimal paths.

This project extends the Track B virtual-channel router from the earlier batch's project, *Design and Implementation of a Parameterized Network-on-Chip Router*.

## Highlights

- 4 × 4 mesh of 16 routers, five ports each
- Duato-based adaptive routing: VC0 uses XY (escape), VC1 to VC3 use minimal adaptive routes
- Credit-based flow control with per-port, per-VC credit counters
- Wormhole switching: the head flit is routed, and body and tail flits follow its latched path
- Separable switch allocation (round-robin, no starvation) and a 5 × 5 crossbar
- Parameterized widths, depths and VC count in one package (`duato_pkg.sv`)

## Routing and deadlock freedom

| VC | Routing | Rule |
|---|---|---|
| VC0 | XY dimension-order (escape) | Used only on the XY port. A packet on VC0 never moves back to an adaptive VC. |
| VC1 to VC3 | Minimal adaptive | Any port that reduces the X or Y distance to the destination |

A head flit prefers a free adaptive VC on a minimal port, choosing the port with the most credits. If no adaptive VC is free, it falls back to VC0 on its XY port. XY routing on a mesh has no cyclic channel dependencies, so the escape subnetwork is deadlock-free. Under Duato's theory, the full routing function is deadlock-free as well.

## Architecture

Each input VC has its own FIFO and lane state machine:

```
flit in → input VC FIFO → route computation → VC allocator → switch allocator → crossbar → output register → link
                              ↑                                       ↑
                        Duato VC selection                  credit gate (per output VC)
```

Lane states: `IDLE → ROUTING → VA → ACTIVE → IDLE`.

## Repository layout

```
duato_pkg.sv           Parameters, port/VC encodings, flit type
duato_vc_fifo.sv       Input VC FIFO (4 flits deep)
duato_rr_arb.sv        Round-robin arbiter helper
duato_route_compute.sv Route computation (XY port and minimal-port mask)
duato_credit_mgr.sv    Downstream credit counters
duato_credit_return.sv Upstream credit return
duato_vc_lane.sv       Per-input-VC state machine
duato_vc_alloc.sv      Duato-based VC allocator
duato_sw_alloc.sv      Separable switch allocator
duato_crossbar.sv      5 × 5 crossbar
duato_output_stage.sv  Output registers and VC release
duato_router_top.sv    One router (top level)
duato_mesh_top.sv      4 × 4 mesh (top level)
rtl/filelist.f         Compile order
smoke/tb_smoke.sv      Smoke test: two packets across the mesh
```

## Default parameters

| Parameter | Value | Defined in |
|---|---|---|
| Ports | 5 (N, E, S, W, Local) | `duato_pkg.sv` |
| VCs per port | 4 (VC0 escape, VC1 to VC3 adaptive) | `duato_pkg.sv` |
| VC FIFO depth | 4 flits | `duato_pkg.sv` |
| Flit width | 32 bits | `duato_pkg.sv` |
| Mesh size | 4 × 4 | `duato_mesh_top.sv` |

Flit layout (proposed, to be confirmed): 2-bit type, 4-bit X destination, 4-bit Y destination, 22-bit payload.

## Getting started

Compile in the order listed in `filelist.f`, with the package first.

**QuestaSim 2021.1 (Windows PowerShell):**

```powershell
vlib work
vlog -sv duato_pkg.sv duato_vc_fifo.sv duato_rr_arb.sv duato_route_compute.sv duato_credit_mgr.sv duato_credit_return.sv duato_vc_lane.sv duato_vc_alloc.sv duato_sw_alloc.sv duato_crossbar.sv duato_output_stage.sv duato_router_top.sv duato_mesh_top.sv smoke/tb_smoke.sv
vsim -c work.tb_smoke -do "run -all; quit -f"
```

**Verilator (lint and smoke test):**

```bash
cd rtl
verilator --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY --top-module duato_mesh_top -f filelist.f
verilator --binary --timing -Wno-fatal -Wno-LATCH -f filelist.f ../smoke/tb_smoke.sv --top-module tb_smoke -o sim
./obj_dir/sim
```

Expected smoke-test output: three flits (HEAD, BODY, TAIL) arrive at PE 6 in order, and one single-flit packet arrives at PE 12.

## Status

| Stage | Scope | Status |
|---|---|---|
| 1. RTL | Blocks B1 to B12, compiles cleanly | Complete. Lint-clean in Verilator and compiles in QuestaSim 2021.1. |
| Smoke test | Two packets across the mesh | Passing |
| 2. Verification | Self-checking testbench, Duato assertions, deadlock watchdog, traffic patterns | In progress |
| 3. Project | Synthesis, timing on ZedBoard (XC7Z020), reports | Not started |

Only the smoke test has been run. Deadlock freedom, credit correctness under load, and the adaptive routing gain are not yet verified.

## Design decisions and open items

- The flit layout is a proposal. The LLD fixes only the 32-bit width.
- Local port uses the credit-based interface, consistent with the HLD.
- An output VC is released when the tail flit leaves the output register.
- Credit counters are registered, so a returned credit is visible one cycle later.
- Packet ordering is not guaranteed under adaptive routing. This is to be confirmed in the specification.
- Destinations outside the mesh are not checked in the RTL.

## Background

The seniors' project, *Design and Implementation of a Parameterized Network-on-Chip Router*, provided the reference Track B virtual-channel router, its coding style, and its module organisation. This project does not copy that RTL. The Duato routing, VC allocator, and the rest of the blocks are specified in this project's HLD and LLD.

## References

1. W. J. Dally and B. Towles, "Route packets, not wires: On-chip interconnection networks," DAC, 2001.
2. W. J. Dally and C. L. Seitz, "Deadlock-free message routing in multiprocessor interconnection networks," IEEE Trans. Computers, 1987.
3. J. Duato, "A new theory of deadlock-free adaptive routing in wormhole networks," IEEE Trans. Parallel and Distributed Systems, 1993.
4. W. J. Dally, "Virtual-channel flow control," IEEE Trans. Parallel and Distributed Systems, 1992.

## Team

Group 5, C-DAC Hyderabad (VLSI). Md. Abdul Kalam, Md. Fawaz Ansari, Md. Khidash, P. Ananditha.
Mentors: Abhinandan, Khalid.

## License

No license is included yet. Add one before accepting external contributions or distributing the code.
