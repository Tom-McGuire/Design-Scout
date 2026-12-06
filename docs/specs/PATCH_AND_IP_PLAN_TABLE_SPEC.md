# Specification: Patch Sheet, IP Allocation Plan & Cable Schedule Table View (`Net-Design` / `Design-Scout`)

## 1. Overview & Goal
Add a synchronized **Table / Patch Sheet View** alongside the interactive Design Canvas so technicians can plan, audit, edit, and export **IP allocations**, **switch port patch sheets**, and **cable run schedules** from the exact same single source of truth as the visual topology—replacing fragile Excel spreadsheets during show prep and load-in.

---

## 2. Workspace View Switcher
In the Top Control Bar / Tier 3 Filter Bar, add a clean view switcher:
- **`Canvas View`** (default interactive topology diagram)
- **`Patch & IP Table`** (full-workspace high-density data table with 3 sub-tabs)

All edits are **two-way live**:
- Wiring a link, changing a port VLAN, or editing an endpoint IP on the **Canvas** updates the **Table** immediately.
- Editing an IP address, port label, VLAN, or device label in the **Table** updates the **Canvas** and re-runs topology validation (`TopologyValidator`) immediately (with full Undo/Redo support).

---

## 3. Three Table Sub-Tabs

### 3.1 Tab 1: IP Allocation Plan
Lists every switch management IP and every endpoint NIC IP across the design, grouped or filterable by **VLAN / Subnet**:
- **Columns**: `VLAN`, `IP Address` (monospace, sortable numerically), `Device Name`, `Interface / NIC`, `Role / Category`, `MAC Address` (editable / synced), `Subnet Status`.
- **Automated Validation Highlights**:
  - **Duplicate IP Conflict** (crimson badge) if two devices/NICs share the same IPv4 address.
  - **Missing IP** (subtle muted badge) for endpoints without an assigned IP yet.
  - **Cross-VLAN / Subnet Warning** (amber badge) if an endpoint's IP doesn't match the subnet of other devices on the same VLAN.
- **Quick Tools**:
  - **Auto-Assign IPs**: Select a VLAN and base range (e.g., `10.101.20.50+`) to sequentially populate unassigned endpoints on that VLAN.
  - **Sync Names/MACs with `shared_devices.db`**: Optional button to import/match friendly device names and real MAC addresses discovered by `ARP-Scout` or `Socket-Scout`.

### 3.2 Tab 2: Switch Port Patch Sheet
Lists every port on every switch (with a switch selector dropdown or `"All Switches"` view, plus a `"Hide Unused Ports"` toggle):
- **Columns**: `Switch`, `Port` (e.g., `P1`..`P24`), `Port Label`, `Media` (`1G RJ45`, `10G SFP+`), `Mode` (`Access` / `Trunk`), `VLAN(s)`, `PoE Load (W)`, `STP State` (`FWD` / `BLK`), `Connected Device & Remote Port`.
- Clicking any row lets you edit the Port Label inline or jump straight to that switch/port on the Canvas (**"Focus on Canvas"**).

### 3.3 Tab 3: Cable Run Schedule
Lists every physical link/cable in the topology:
- **Columns**: `Cable ID` (e.g., `CBL-01`), `From Device / Port`, `To Device / Port`, `Media Type` (`Cat6A RJ45` / `SFP+ Fiber`), `Negotiated Speed` (`100M` / `1G` / `10G`), `VLAN / Trunk Summary`, `PoE`, `Status` (`OK` / `STEP-DOWN` / `STP BLK` / `MISMATCH`).

---

## 4. Export Options (Rack & Crew Handout)
Add export actions directly in the Table toolbar (and the Top Bar overflow menu):
1. **Export CSV**: Exports the active tab (`ip_plan.csv`, `port_patch_sheet.csv`, or `cable_schedule.csv`).
2. **Copy Markdown Table**: Copies formatted Markdown for pasting into show reports or GitHub.
3. **Export Printable HTML / PDF Patch Sheet**: Generates a clean, light-mode printable patch sheet (matching `USER_MANUAL.pdf` styling) with all 3 tables for FOH, dimmer beach, and rack doors.

---

## 5. Testing & Verification
- Add unit tests for numeric IP sorting, duplicate IP detection, auto-assign IP ranges, and CSV/Markdown export formatting.
- Add widget tests verifying switching between `Canvas View` and `Patch & IP Table` and verifying two-way edits reflect on both views.
- Run `flutter analyze` and `flutter test` with zero errors.
