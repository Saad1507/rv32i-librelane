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
| VPWR (1.8 V) | 0.194 mV | ~negligible |
| VGND | 0.382 mV | ~negligible |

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
| Hold Worst Slack | `max_ss_100C_1v60` | **+0.2548 ns** ✅ |
| Hold TNS | All corners | 0.0000 ns ✅ |
| Hold Violations | All corners | 0 ✅ |
| Setup Worst Slack | `max_ss_100C_1v60` | **+5.1393 ns** ✅ |
| Setup TNS | All corners | 0.0000 ns ✅ |
| Setup Violations | All corners | 0 ✅ |

**Timing interpretation:** The design passes all setup and hold checks at every corner with substantial margin. At the nominal corner (tt/25°C/1.8V), the worst setup slack is **+10.55 ns** (against a 20 ns period), meaning the critical path completes in approximately `20 − 10.55 = 9.45 ns`. The actual critical path from `resetn` through the PicoRV32 decode/execute logic spans multiple buffered fanout stages and terminates at a flip-flop in the register file or control datapath.

**Estimated Fmax (Run 2):** The critical data path delay is ~9.45 ns at the nominal corner and ~14.86 ns at the worst slow-slow corner. This implies:

> **Fmax ≈ 1 / 14.86 ns ≈ 67 MHz** (inferred from slow-slow worst path)

This is a conservative corner estimate. At nominal conditions the achievable frequency would be higher, but 67 MHz represents the process-corner-safe maximum frequency.

### DRC — Run 2

| Tool | DRC Errors |
| :--- | :--- |
| Magic | **0** ✅ |
| KLayout | **0** ✅ |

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
| LVS Device Differences | **0** ✅ |
| LVS Net Differences | **0** ✅ |
| LVS Unmatched Devices | **0** ✅ |
| LVS Unmatched Nets | **0** ✅ |
| Overall Result | **PASS** ✅ |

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
| Timing Repair Buffers | 2,426 | **2,874** | +448 |
| Combinational Cells | 5,303 | 5,305 | +2 |
| Sequential Cells | 1,816 | 1,816 | 0 |

The resizer inserted **448 additional buffers** versus Run 2, reflecting the extra effort required to drive long paths to sub-5 ns levels.

### CTS — Run 3

| Metric | Run 2 | Run 3 |
| :--- | :--- | :--- |
| Worst Setup Skew | 0.238 ns | **0.223 ns** |
| Worst Hold Skew | −0.234 ns | **−0.222 ns** |

Clock skew is marginally better in Run 3, consistent with the slightly more compact clustering that results from higher buffer insertion.

### PDN — Run 3

The PDN configuration is identical to Run 2. IR drop increased significantly due to the ~4× higher power:

| Rail | Worst IR Drop | Average IR Drop |
| :--- | :--- | :--- |
| VPWR (1.8 V) | **0.880 mV** | ~0.178 mV avg on VGND |
| VGND | **1.246 mV** | — |

Total power at 5 ns (Run 3) is **~65.73 mW** vs. ~15.85 mW at 20 ns — approximately 4× higher due to the higher switching activity frequency. IR drop remains well within typical 10% rail tolerance.

### Routing — Run 3

| Metric | Run 2 | Run 3 |
| :--- | :--- | :--- |
| Global Route Wirelength | 615,079 | **641,562** |
| Detailed Route Wirelength | 437,872 | **457,484** |
| Max Net Wirelength | 800.5 | **818.41** |

Run 3 required ~4.6% more total wirelength due to the additional buffers inserted during post-CTS timing repair. The routing completed cleanly with zero DRC violations.

### STA — Run 3

This is the most critical distinction between the two runs.

| Metric | Worst-Case Corner | Value |
| :--- | :--- | :--- |
| Hold Worst Slack | `max_ss_100C_1v60` | **+0.1189 ns** ✅ |
| Hold TNS | All corners | 0.0000 ns ✅ |
| Hold Violations | All corners | 0 ✅ |
| Setup Worst Slack | `max_ss_100C_1v60` | **−2.6406 ns** ❌ |
| Setup TNS | `max_ss_100C_1v60` | −2,215 ns (4,844 paths) ❌ |
| Setup Violations | All corners combined | **4,844** ❌ |

**Timing interpretation:** The 5 ns constraint is **not met** at the slow-slow corner. At the nominal `tt_025C_1v80` corner, setup slack is **+1.15 ns** (passing) — meaning the design *would* function correctly at the nominal PVT operating point. However, at the worst slow-corner (`ss_100C_1v60`), 4,844 paths fail with a worst slack of −2.64 ns.

**Estimated Fmax (Run 3):** The critical path arrives at the register endpoint at approximately `5 + 2.64 = 7.64 ns` at the worst slow corner. This implies:

> **Fmax ≈ 1 / 7.64 ns ≈ 130 MHz** (inferred from slow-slow critical path; conservatively process-corner safe)

At the nominal corner, where timing passes cleanly, Fmax is approximately:

> **Fmax_nominal ≈ 1 / (5 − 1.15) ns ≈ 1 / 3.85 ns ≈ 260 MHz** (nominal corner only)

### DRC — Run 3

| Tool | DRC Errors |
| :--- | :--- |
| Magic | **0** ✅ |
| KLayout | **0** ✅ |

### LVS — Run 3

```
Circuit 1 contains 10,957 devices, Circuit 2 contains 10,957 devices.
Circuit 1 contains 10,926 nets,    Circuit 2 contains 10,926 nets.
Final result: Circuits match uniquely.
```

| Metric | Value |
| :--- | :--- |
| LVS Device Differences | **0** ✅ |
| LVS Net Differences | **0** ✅ |
| Overall Result | **PASS** ✅ |

### GDS — Run 3

GDSII generated successfully. The layout is visually nearly identical to Run 2, reflecting the same die dimensions and topology; the differences lie in internal buffer placement.

#### Run 3 — 5 ns / 200 MHz Constraint Layout
![Run 3 GDS — 5 ns](gds_images/run_3_5ns/gds_5ns.png)

---

## Run Comparison

| Parameter | Run 2 | Run 3 |
| :--- | :--- | :--- |
| **Clock Constraint** | 20 ns (50 MHz target) | 5 ns (200 MHz target) |
| **Die Area** | 355,200 µm² | 355,200 µm² |
| **Core Area** | 307,539 µm² | 307,539 µm² |
| **Utilization** | 44.28% | 46.31% |
| **Cell Count (final)** | 66,414 | 65,410 |
| **Sequential Cells** | 1,816 | 1,816 |
| **Timing Repair Buffers** | 2,426 | 2,874 |
| **Worst Hold Slack** | +0.2548 ns ✅ | +0.1189 ns ✅ |
| **Worst Setup Slack** | +5.1393 ns ✅ | −2.6406 ns ❌ |
| **Setup Violations** | 0 ✅ | 4,844 ❌ |
| **Estimated Fmax (slow corner)** | ~67 MHz | ~130 MHz |
| **Total Power** | ~15.85 mW | ~65.73 mW |
| **Worst IR Drop (VPWR)** | 0.194 mV | 0.880 mV |
| **Worst Clock Skew** | 0.238 ns | 0.223 ns |
| **Route Wirelength** | 437,872 | 457,484 |
| **DRC (Magic)** | **0** ✅ | **0** ✅ |
| **DRC (KLayout)** | **0** ✅ | **0** ✅ |
| **LVS** | **PASS** ✅ | **PASS** ✅ |
| **GDS** | Generated ✅ | Generated ✅ |

---

## Timing Analysis

The two runs reveal a classic ASIC design tradeoff:

**Run 2 (20 ns)** demonstrates that the RV32I implementation in SKY130A can deliver a **DRC-clean, LVS-correct GDSII layout** comfortably within a relaxed timing budget. Every setup and hold path passes across all 9 PVT corners, and the estimated worst-case Fmax is approximately **67 MHz**.

**Run 3 (5 ns)** proves that the OpenROAD physical resizer can push the critical path down to approximately 7.64 ns under the slow-slow corner by inserting 448 additional buffers (total 2,874 timing-repair buffers vs. 2,426 in Run 2), increasing utilization by 2%, and adding ~4.6% wirelength. However, the 5 ns target cannot be met at the worst PVT corner. The design **passes timing at the nominal `tt_025C_1v80` corner** (slack +1.15 ns), but **fails at `ss_100C_1v60`** with a worst slack of −2.64 ns.

**Conclusion on maximum frequency:** The actual achievable maximum frequency of this RV32I design in SKY130A (process-corner-safe) is approximately:

> **Fmax ≈ 1 / 7.64 ns ≈ 130 MHz** (at worst slow-slow corner with 5 ns constraint)

To achieve full timing closure at 5 ns across all corners, additional iterations of floorplan optimization, cell upsizing, or logic restructuring would be required.

---

## Physical Design Analysis

Both layouts share identical die and core dimensions. The internal placement differs: Run 3 has a denser arrangement of timing-repair buffers distributed across the core to drive critical paths shorter. The GDS screenshots below confirm the two layouts are structurally similar, with no significant difference in macro-level placement topology.

The 20 µm core-to-die margin proved critical: it fully accommodates the PDN core ring geometry (ring offset + width + spacing + width = ~15.9 µm) and eliminates the boundary violation that plagued earlier configurations.

---

## Limitations and Observations

1. **Run 3 fails timing at the slow-slow corner.** The 5 ns constraint is met only at the nominal PVT corner. Any design targeting 200 MHz in production would require additional timing closure work.
2. **LVS was run via Netgen and passed for both runs.** Circuits match uniquely with zero device, net, or pin mismatches in both cases.
3. **Power at 5 ns is 4× higher than at 20 ns.** If power consumption is a constraint, the 20 ns (50 MHz) operating point is considerably more energy-efficient.
4. **Critical path goes through `resetn` input buffering.** The worst setup path begins at the `resetn` input port, passes through several levels of buffering and distribution logic, and terminates in the register file or control datapath. Constraining the reset path separately may yield small timing improvements.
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

This project demonstrates a complete and verified RV32I RTL-to-GDS flow in the SKY130A 130 nm technology using the LibreLane open-source ASIC toolchain. Both runs produce:

- **DRC-clean** GDSII (0 Magic, 0 KLayout violations)
- **LVS-passing** layouts (Netgen — circuits match uniquely)
- Fully verified **place-and-route** with timing-driven placement, CTS, and post-route resizing

The 20 ns experiment establishes a baseline safe design point with ~67 MHz worst-case Fmax. The 5 ns experiment pushes the design to ~130 MHz at the worst process corner, with nominal-corner timing passing at 5 ns. Together, these two runs map the timing performance envelope of this RV32I implementation in SKY130A.
