# RV32I RTL-to-GDS using LibreLane and SKY130A

A complete ASIC physical design implementation of an RV32I processor, from RTL to GDSII, using the **LibreLane** (OpenLane 2) digital flow on the **SkyWater SKY130A 130 nm** open-source process development kit.

The project includes two fabrication experiments at different timing targets — **20 ns (50 MHz base constraint)** and **5 ns (200 MHz aggressive constraint)** — to compare physical implementation outcomes, understand routing headroom, and characterize the achievable maximum frequency of this core in SKY130A.

---

## Repository Structure

```text
rv32i_librelane/
├── src/
│   ├── picorv32.v          # PicoRV32 RISC-V core (RV32I, comment-stripped)
│   ├── rv32i_top.v         # Top-level integration wrapper
│   ├── rv32i_rom.v         # Instruction ROM
│   ├── impl.sdc            # Implementation timing constraints (SDC)
│   └── signoff.sdc         # Signoff timing constraints (SDC)
├── verify/
│   └── rv32i_tb.v          # Simulation testbench
├── runs/
│   ├── run_2/              # Run 2 — 20 ns clock period (base, ~50 MHz target)
│   └── run_3/              # Run 3 — 5 ns clock period (aggressive, 200 MHz target)
├── gds_images/
│   ├── run_2_10ns/
│   │   └── gds_10ns.png    # GDS layout screenshot, Run 2
│   └── run_3_5ns/
│       └── gds_5ns.png     # GDS layout screenshot, Run 3
├── config.yaml             # LibreLane flow configuration
├── pin_order.cfg           # IO pin placement constraints
├── .gitignore
└── README.md
```

---

## Architecture and RTL

The design implements an **RV32I** (32-bit base integer RISC-V) processor using the **PicoRV32** core as the central execution engine. The top-level module `rv32i_top` wires the core to an on-chip instruction ROM, a data RAM, and a memory-mapped GPIO peripheral.

| Parameter | Value |
| :--- | :--- |
| ISA | RV32I |
| Core | PicoRV32 |
| Top Module | `rv32i_top` |
| Clock Port | `clk` |
| Reset | `resetn` (active-low synchronous) |
| Outputs | `gpio_out[31:0]`, `trap` |
| ROM Size | 512 bytes |
| RAM Size | 32 bytes |
| GPIO Base Address | `0x3FC` |

---

## Toolchain and Technology

| Tool | Role |
| :--- | :--- |
| LibreLane (OpenLane 2) | End-to-end RTL-to-GDS flow orchestration |
| Yosys | RTL synthesis and technology mapping |
| OpenROAD | Floorplan, global placement, CTS, routing, STA, PDN |
| Magic | GDSII stream-out, SPICE extraction, DRC |
| KLayout | GDSII rendering, XOR DRC, additional DRC |
| Netgen | Layout vs. Schematic (LVS) verification |
| SKY130A PDK | SkyWater 130 nm standard cell library |

---

## LibreLane Configuration

The `config.yaml` encodes every physical implementation decision. The values were tuned after analyzing failed intermediate runs.

### Design Basics

```yaml
DESIGN_NAME: rv32i_top
VERILOG_FILES: dir::src/*.v
CLOCK_PORT: clk
CLOCK_PERIOD: 5             # ns — overridden per run by pdk:: key
SYNTH_STRATEGY: "DELAY 0"   # optimize for delay rather than area
```

`SYNTH_STRATEGY: DELAY 0` instructs Yosys to choose cells and logic networks that minimize path delay, at the cost of potentially larger area.

### Floorplan — Absolute Sizing

The floorplan uses **absolute** sizing rather than relative utilization targeting:

```yaml
FP_SIZING: absolute
DIE_AREA:  [0, 0, 592, 600]   # 592 × 600 µm = 355,200 µm²
CORE_AREA: [20, 20, 572, 580] # 552 × 560 µm = 309,120 µm²
```

This yields a **uniform 20 µm margin** on all four sides between the core boundary and the die edge. The 20 µm margin was deliberately calculated to fully contain the PDN core ring (which requires offset 8 + width 3.1 + spacing 1.7 + width 3.1 = ~15.9 µm from the core edge), leaving 4.1 µm of clearance. Earlier iterations using relative sizing (45% utilization) produced a 5.52 µm margin — insufficient for the ring — which triggered `PDN-0239: Ring shape falls outside the die bounds` errors.

### Power Distribution Network (PDN)

```yaml
FP_PDN_CORE_RING: true
FP_PDN_HORIZONTAL_LAYER: met5
FP_PDN_VERTICAL_LAYER:   met4
PDN_VWIDTH:  3.1       # µm strap width (vertical, met4)
PDN_HWIDTH:  3.1       # µm strap width (horizontal, met5)
PDN_VPITCH:  90        # µm strap pitch
PDN_HPITCH:  90        # µm strap pitch
PDN_VOFFSET: 10
PDN_HOFFSET: 10
```

The strap pitch was **relaxed from 30 µm to 90 µm**. An earlier dense 30 µm grid consumed excess met4/met5 resources that the detailed router needed for signal routing. The design's total power is ~15–65 mW depending on the run, giving an IR drop of well under 1 mV on a 1.8 V rail, which does not require a tight strap pitch.

### Placement Settings

```yaml
PL_TARGET_DENSITY: 0.55
PL_TIMING_DRIVEN: true
PL_RESIZER_TIMING_OPTIMIZATIONS: true
PL_RESIZER_DESIGN_OPTIMIZATIONS: true
PL_RESIZER_BUFFER_INPUT_PORTS: true
PL_RESIZER_MAX_SLEW_MARGIN: 10
PL_RESIZER_MAX_CAP_MARGIN: 10
GPL_CELL_PADDING: 2
DPL_CELL_PADDING: 2
```

The placement density cap of 55% provides headroom above the achieved 44–46% core utilization, preventing the placer from packing cells so tightly that the router cannot find legal paths.

### CTS

```yaml
CTS_CLK_BUFFERS:
  - sky130_fd_sc_hd__clkbuf_1
  - sky130_fd_sc_hd__clkbuf_2
  - sky130_fd_sc_hd__clkbuf_4
  - sky130_fd_sc_hd__clkbuf_8
CTS_ROOT_BUFFER: sky130_fd_sc_hd__clkbuf_8
CTS_SINK_CLUSTERING_ENABLE: true
CTS_SINK_CLUSTERING_SIZE: 8
CTS_SINK_CLUSTERING_MAX_DIAMETER: 30
```

Clustering the clock sinks into groups of 8 within a 30 µm diameter reduces the fanout at each buffer level and keeps insertion delays uniform across the tree.

### Signal Integrity Constraints

```yaml
MAX_TRANSITION_CONSTRAINT: 0.75   # ns
MAX_FANOUT_CONSTRAINT: 10
MAX_CAPACITANCE_CONSTRAINT: 0.2   # pF
```

---

## Pin Placement Strategy

`pin_order.cfg` explicitly assigns every IO port to a named die edge:

```
#N  → clk, resetn
#S  → trap
#E  → gpio_out[16:31]
#W  → gpio_out[0:15]
```

**Design rationale:**

- **Clock and reset on the North edge**: placing control signals together at the top edge keeps them separate from data outputs and minimizes parasitic interaction. The `@min_distance=0.1` directive uniformly distributes these two pins across the North edge.
- **Trap isolated on the South edge**: the `trap` exception output carries a flag rather than high-speed data. Placing it on the South edge electrically isolates it from the clock inputs on the North edge.
- **GPIO split across East and West**: the full 32-bit GPIO bus is divided — bits [16:31] on the East, bits [0:15] on the West. This prevents routing a 32-wide bus to a single side of the die, which would create a severe congestion hotspot at the IO boundary. The regex-based assignment (`gpio_out\[(?:1[6-9]|2[0-9]|3[01])\]`) ensures correct bit grouping without manual enumeration.

---

## RTL-to-GDS Flow

```
RTL (picorv32.v, rv32i_top.v, rv32i_rom.v)
  ↓  Yosys: synthesis + technology mapping to sky130_fd_sc_hd
Netlist
  ↓  OpenROAD: floorplanning (FP_SIZING=absolute)
Floorplan
  ↓  OpenROAD: power grid generation (PDN — met4/met5 straps + core ring)
PDN
  ↓  OpenROAD: global placement (timing-driven, GPL_CELL_PADDING=2)
Placed Netlist
  ↓  OpenROAD: post-placement resizer + timing repair
Optimized Placement
  ↓  OpenROAD: Clock Tree Synthesis (CTS)
Clock Tree
  ↓  OpenROAD: post-CTS STA + resizer
Timing-Clean Placement
  ↓  OpenROAD: global routing → antenna repair → detailed routing
Routed Netlist
  ↓  OpenROAD: fill insertion, RCX parasitics, post-route STA
  ↓  OpenROAD: IR drop analysis
  ↓  Magic: GDSII stream-out + SPICE extraction + DRC
  ↓  KLayout: GDSII render + DRC
  ↓  Netgen: LVS (schematic vs. extracted)
GDSII
```

---

## Run 2 — 20 ns Clock Period (Base Experiment)

This run was performed with a **20 ns clock period constraint** evaluated at the `nom_tt_025C_1v80` corner (nominal temperature/process/voltage). The intent was to confirm that the design achieves a clean DRC/LVS-passing layout with comfortable timing margins before attempting a more aggressive constraint.

> **Note:** The `config.yaml` lists `CLOCK_PERIOD: 5` in the top-level section, but the `pdk::sky130*` override key re-asserts `CLOCK_PERIOD: 5.0` only for Run 3. `run_2/resolved.json` shows the actual value used was **20 ns**.

### Synthesis — Run 2

Yosys synthesized the RTL to 7,216 cells from the `sky130_fd_sc_hd` library.

| Metric | Value |
| :--- | :--- |
| Total cells after synthesis | 7,216 |
| Sequential cells (DFF) | 1,816 (`sky130_fd_sc_hd__dfxtp_2`) |
| MUX cells | 2,107 (`mux2_1` + `mux4_2`) |
| Synthesis check errors | 0 |
| Chip area (synthesis estimate) | 99,639 µm² |
| Sequential cell area | 38,627 µm² (38.77% of chip area) |

The dominant cell type after DFFs is the MUX2/MUX4 tree, which reflects the instruction decode and execute multiplexing paths in the PicoRV32 core.

### Floorplan — Run 2

| Parameter | Value |
| :--- | :--- |
| Die Area | 592 × 600 µm = 355,200 µm² |
| Core Area | 552 × 560 µm = 309,120 µm² |
| Die-to-Core Margin | 20 µm (all sides) |
| PDN Ring | Fits within margin (ring clearance ~15.9 µm) |

### Placement — Run 2

After global placement, resizing, and detailed placement:

| Parameter | Value |
| :--- | :--- |
| Final Cell Count (incl. fill/buffers) | 66,414 |
| Utilization | 44.28% |
| Combinational Cells | 5,303 |
| Sequential Cells | 1,816 |
| Timing Repair Buffers | 2,426 |
| Power Grid Violations | 0 |

The resizer inserted **2,426 timing-repair buffers** to drive long nets within the transition and capacitance constraints.

### CTS — Run 2

TritonCTS clustered the 1,816 flip-flop sinks and built the clock tree using `sky130_fd_sc_hd__clkbuf_{1,2,4,8}` with the size-8 root buffer. The resulting clock skew (worst-case across all corners) was measured at:

| Metric | Value |
| :--- | :--- |
| Worst Setup Skew | 0.238 ns (nom_tt) |
| Worst Hold Skew | −0.234 ns (nom_tt) |
| Hold violations after CTS | 0 |

### PDN — Run 2

The power distribution network was generated with:
- A core ring on met4 (vertical) and met5 (horizontal)
- Strap pitch of 90 µm on both axes
- Zero power-grid violations

IR drop analysis at the nominal corner:

| Rail | Worst IR Drop | Average IR Drop |
| :--- | :--- | :--- |
| VPWR (1.8 V) | 0.194 mV | negligible |
| VGND | 0.382 mV | negligible |

The IR drop is extremely low because the design's total power at 20 ns is only **~15.85 mW**.

### Routing — Run 2

| Metric | Value |
| :--- | :--- |
| Global Route Wirelength | 615,079 units |
| Detailed Route Wirelength | 437,872 units |
| Max Net Wirelength | 800.5 units |
| Routing DRC Violations | 0 (resolved after RRR iterations) |

### STA — Run 2

Post-route STA was performed across 9 PVT corners. The worst-case results (across all corners) are:

| Metric | Worst-Case Corner | Value |
| :--- | :--- | :--- |
| Hold Worst Slack | `max_ss_100C_1v60` | +0.2548 ns |
| Hold TNS | All corners | 0.0000 ns |
| Hold Violations | All corners | 0 |
| Setup Worst Slack | `max_ss_100C_1v60` | +5.1393 ns |
| Setup TNS | All corners | 0.0000 ns |
| Setup Violations | All corners | 0 |

**Timing interpretation:** The design passes all setup and hold checks at every corner with substantial margin. At the nominal corner (tt/25°C/1.8V), the worst setup slack is +10.55 ns against a 20 ns period. The actual critical path completes in approximately `20 − 10.55 = 9.45 ns` at nominal, and `20 − 5.14 = 14.86 ns` at the worst slow-slow corner. The path originates at the `resetn` input port and propagates through PicoRV32 decode/execute logic before terminating at a register file flip-flop.

**Frequency Analysis — Run 2:**

The clock period constraint was 20 ns. The critical path delay at each corner is derived as `T_period − WNS`:

| Corner | WNS | Critical Path Delay | Implied Fmax |
| :--- | :--- | :--- | :--- |
| nom_tt_025C_1v80 | +10.55 ns | 9.45 ns | ~105 MHz |
| max_ss_100C_1v60 | +5.14 ns | 14.86 ns | ~67 MHz |

The process-corner-safe maximum frequency for Run 2 is **~67 MHz**, derived from the worst slow-slow corner. At the nominal operating condition the design is capable of approximately **~105 MHz**.

### DRC — Run 2

| Tool | DRC Errors |
| :--- | :--- |
| Magic | 0 |
| KLayout | 0 |

Both Magic and KLayout report zero DRC violations. The layout is fully DRC-clean.

### LVS — Run 2

Netgen performed a schematic-vs-layout comparison between the post-route gate-level netlist and the SPICE extracted from Magic:

```
Circuit 1 contains 10,518 devices, Circuit 2 contains 10,518 devices.
Circuit 1 contains 10,489 nets,    Circuit 2 contains 10,489 nets.
Final result: Circuits match uniquely.
```

| Metric | Value |
| :--- | :--- |
| LVS Device Differences | 0 |
| LVS Net Differences | 0 |
| LVS Unmatched Devices | 0 |
| LVS Unmatched Nets | 0 |
| Overall Result | Circuits match uniquely |

### GDS — Run 2

GDSII was successfully generated via Magic stream-out and verified by KLayout rendering. The XOR check between the Magic GDS and KLayout GDS showed no geometric differences.

#### Run 2 — 20 ns / Base Constraint Layout
![Run 2 GDS — 20 ns](gds_images/run_2_10ns/gds_10ns.png)

---

## Run 3 — 5 ns Clock Period (Aggressive Experiment)

This run applies a **5 ns (200 MHz) clock period constraint** to observe how the OpenROAD synthesis resizer, placer, and STA engine respond when forced to meet a much tighter target. The floorplan is identical to Run 2 — the only change is the clock period.

### Synthesis — Run 3

Yosys ran with the same `SYNTH_STRATEGY: DELAY 0` setting. Because synthesis itself is not timing-closure-aware in the same way as the physical resizer, the post-synthesis cell count and area is **identical to Run 2** (7,216 cells, 99,639 µm²). Timing differentiation occurs in the post-placement resizer and CTS stages.

### Placement — Run 3

Under the 5 ns constraint, the OpenROAD timing-driven placer and resizer aggressively upsized gates and inserted additional buffers to reduce long-path delays.

| Parameter | Run 2 | Run 3 | Δ |
| :--- | :--- | :--- | :--- |
| Final Cell Count | 66,414 | 65,410 | −1,004 |
| Utilization | 44.28% | 46.31% | +2.03% |
| Timing Repair Buffers | 2,426 | 2,874 | +448 |
| Combinational Cells | 5,303 | 5,305 | +2 |
| Sequential Cells | 1,816 | 1,816 | 0 |

The resizer inserted **448 additional buffers** versus Run 2, reflecting the extra effort required to drive long paths to sub-5 ns levels.

### CTS — Run 3

| Metric | Run 2 | Run 3 |
| :--- | :--- | :--- |
| Worst Setup Skew | 0.238 ns | 0.223 ns |
| Worst Hold Skew | −0.234 ns | −0.222 ns |

Clock skew is marginally better in Run 3, consistent with the slightly more compact clustering that results from higher buffer insertion.

### PDN — Run 3

The PDN configuration is identical to Run 2. IR drop increased significantly due to the ~4× higher power:

| Rail | Worst IR Drop | Average IR Drop |
| :--- | :--- | :--- |
| VPWR (1.8 V) | 0.880 mV | ~0.178 mV avg on VGND |
| VGND | 1.246 mV | — |

Total power at 5 ns (Run 3) is **~65.73 mW** vs. ~15.85 mW at 20 ns — approximately 4× higher due to the higher switching activity frequency. IR drop remains well within typical 10% rail tolerance.

### Routing — Run 3

| Metric | Run 2 | Run 3 |
| :--- | :--- | :--- |
| Global Route Wirelength | 615,079 | 641,562 |
| Detailed Route Wirelength | 437,872 | 457,484 |
| Max Net Wirelength | 800.5 | 818.41 |

Run 3 required ~4.6% more total wirelength due to the additional buffers inserted during post-CTS timing repair. The routing completed cleanly with zero DRC violations.

### STA — Run 3

This is the most critical distinction between the two runs.

| Metric | Worst-Case Corner | Value |
| :--- | :--- | :--- |
| Hold Worst Slack | `max_ss_100C_1v60` | +0.1189 ns |
| Hold TNS | All corners | 0.0000 ns |
| Hold Violations | All corners | 0 |
| Setup Worst Slack | `max_ss_100C_1v60` | −2.6406 ns |
| Setup TNS | `max_ss_100C_1v60` | −2,215 ns (4,844 paths) |
| Setup Violations | All corners combined | 4,844 |

**Timing interpretation:** The 5 ns constraint is not met at the slow-slow corner. At the nominal `tt_025C_1v80` corner, setup slack is +1.15 ns (timing passes) — the design would function correctly at the nominal PVT operating point. However, at the worst slow-corner (`ss_100C_1v60`), 4,844 paths fail with a worst slack of −2.64 ns, indicating the constraint is too tight for this library and process corner.

**Frequency Analysis — Run 3:**

The clock period constraint was 5 ns. The critical path delay at each corner is derived as `T_period − WNS`:

| Corner | WNS | Critical Path Delay | Implied Fmax |
| :--- | :--- | :--- | :--- |
| nom_tt_025C_1v80 | +1.15 ns | 3.85 ns | ~260 MHz |
| max_ss_100C_1v60 | −2.64 ns | 7.64 ns | ~131 MHz |

The timing constraint of 5 ns is **met at the nominal corner** but **not met at the slow-slow corner**. The process-corner-safe maximum frequency is **~131 MHz**, representing the frequency at which the design would reliably close timing even under worst-case process, voltage, and temperature conditions.

### DRC — Run 3

| Tool | DRC Errors |
| :--- | :--- |
| Magic | 0 |
| KLayout | 0 |

### LVS — Run 3

```
Circuit 1 contains 10,957 devices, Circuit 2 contains 10,957 devices.
Circuit 1 contains 10,926 nets,    Circuit 2 contains 10,926 nets.
Final result: Circuits match uniquely.
```

| Metric | Value |
| :--- | :--- |
| LVS Device Differences | 0 |
| LVS Net Differences | 0 |
| Overall Result | Circuits match uniquely |

### GDS — Run 3

GDSII generated successfully. The layout is visually nearly identical to Run 2, reflecting the same die dimensions and topology; the differences lie in internal buffer placement.

#### Run 3 — 5 ns / 200 MHz Constraint Layout
![Run 3 GDS — 5 ns](gds_images/run_3_5ns/gds_5ns.png)

---

## Run Comparison

| Parameter | Run 2 | Run 3 |
| :--- | :--- | :--- |
| **Clock Constraint** | 20 ns | 5 ns |
| **Target Frequency** | 50 MHz | 200 MHz |
| **Die Area** | 355,200 µm² | 355,200 µm² |
| **Core Area** | 307,539 µm² | 307,539 µm² |
| **Utilization** | 44.28% | 46.31% |
| **Cell Count (final)** | 66,414 | 65,410 |
| **Sequential Cells** | 1,816 | 1,816 |
| **Timing Repair Buffers** | 2,426 | 2,874 |
| **Worst Hold Slack** | +0.2548 ns | +0.1189 ns |
| **Worst Setup Slack** | +5.1393 ns | −2.6406 ns |
| **Setup Violations** | 0 | 4,844 |
| **Critical Path (nom corner)** | 9.45 ns | 3.85 ns |
| **Critical Path (ss corner)** | 14.86 ns | 7.64 ns |
| **Fmax — Nominal Corner** | ~105 MHz | ~260 MHz |
| **Fmax — Slow-Slow Corner** | ~67 MHz | ~131 MHz |
| **Total Power** | ~15.85 mW | ~65.73 mW |
| **Worst IR Drop (VPWR)** | 0.194 mV | 0.880 mV |
| **Worst Clock Skew** | 0.238 ns | 0.223 ns |
| **Route Wirelength** | 437,872 | 457,484 |
| **DRC (Magic)** | 0 errors | 0 errors |
| **DRC (KLayout)** | 0 errors | 0 errors |
| **LVS** | Circuits match uniquely | Circuits match uniquely |
| **GDS** | Generated | Generated |

---

## Timing Analysis

The two runs reveal a classic ASIC design tradeoff between achievable frequency, routing congestion, and timing closure across process corners.

**Run 2 (20 ns)** demonstrates that the RV32I implementation in SKY130A achieves a fully DRC-clean, LVS-correct GDSII layout with every setup and hold path passing across all 9 PVT corners. The critical path at the nominal operating corner completes in 9.45 ns, corresponding to approximately **105 MHz**. At the process-corner-safe worst-case condition (slow-slow), this degrades to 14.86 ns, or approximately **67 MHz**.

**Run 3 (5 ns)** demonstrates the aggressive timing closure capability of the OpenROAD physical resizer. By inserting 448 additional buffers (total 2,874) and accepting a 2% higher utilization, the resizer successfully compressed the critical path to 3.85 ns at the nominal corner — sufficient to pass the 5 ns constraint with a positive slack of +1.15 ns, corresponding to approximately **260 MHz** at nominal conditions. However, at the worst slow-slow process corner the path degrades to 7.64 ns, exceeding the 5 ns budget by 2.64 ns and leaving 4,844 setup violations. The process-corner-safe Fmax for Run 3 is approximately **131 MHz**.

**Summary of Fmax characterization:**

| Condition | Run 2 | Run 3 |
| :--- | :--- | :--- |
| Nominal corner (tt/25°C/1.8V) | ~105 MHz | ~260 MHz |
| Worst-case corner (ss/100°C/1.6V) | ~67 MHz | ~131 MHz |
| Timing closure status | Full closure all corners | Nominal only |

The architectural maximum frequency of this RV32I implementation in SKY130A, for a design that closes timing across all process corners, lies in the **67–131 MHz** range depending on constraint aggressiveness and acceptable margin.

---

## Physical Design Analysis

Both layouts share identical die and core dimensions. The internal placement differs: Run 3 has a denser arrangement of timing-repair buffers distributed across the core to drive critical paths shorter. The GDS screenshots confirm the two layouts are structurally similar, with no significant difference in macro-level placement topology.

The 20 µm core-to-die margin proved critical: it fully accommodates the PDN core ring geometry (ring offset + width + spacing + width = ~15.9 µm) and eliminates the boundary violation that plagued earlier configurations.

---

## Limitations and Observations

1. **Run 3 does not achieve full timing closure.** The 5 ns constraint is met at the nominal PVT corner but fails at the slow-slow corner by 2.64 ns. A design targeting 200 MHz in production would require additional floorplan optimization, cell upsizing, or logic restructuring.
2. **LVS passed for both runs via Netgen.** Circuits match uniquely with zero device, net, or pin mismatches in both cases.
3. **Power at 5 ns is approximately 4× higher than at 20 ns.** For power-sensitive applications, the 20 ns operating point (~67 MHz, ~15.85 mW) is considerably more energy-efficient.
4. **The critical path originates at the `resetn` input port.** It propagates through several levels of buffering and distribution logic before terminating in the register file or control datapath. Separate reset path constraints may yield marginal timing improvements.
5. **371 unannotated nets** were reported at STA signoff in both runs. These are typical for unannotated power/ground and clock-buffer tap nets in the SKY130A standard cell library and do not indicate functional or timing issues.

---

## Reproducibility

To reproduce the flow:

```bash
# Install LibreLane and SKY130A PDK
pip install librelane
volare enable <sky130a-version>

# Run with 20 ns constraint (modify CLOCK_PERIOD in config.yaml to 20)
librelane config.yaml

# Run with 5 ns constraint (modify CLOCK_PERIOD in config.yaml to 5)
librelane config.yaml
```

All source files are clean, comment-free synthesizable Verilog. The `impl.sdc` and `signoff.sdc` provide the timing constraint scripts used during PnR and signoff STA respectively.

---

## Conclusion

This project demonstrates a complete and verified RV32I RTL-to-GDS flow in the SKY130A 130 nm technology using the LibreLane open-source ASIC toolchain. Both runs produce DRC-clean GDSII output (zero violations in both Magic and KLayout) and pass LVS with circuits matching uniquely via Netgen.

The 20 ns experiment establishes a fully timing-closed baseline at approximately **67 MHz** (worst-case process corner) and **105 MHz** (nominal corner). The 5 ns experiment pushes the resizer to achieve approximately **131 MHz** (worst-case) and **260 MHz** (nominal), at the cost of 448 additional timing-repair buffers and partial timing closure at the slow-slow corner. Together, the two runs map the timing performance envelope of this PicoRV32-based RV32I implementation in SKY130A.
