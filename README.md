# Design Scout — Test sACN Multicast VLANs, Simulate STP & Catch Network Faults Before Show

**Catch show-stopping Layer 2 and Layer 3 network mistakes before you plug in a single cable.** On live-production, touring, and AV networks, a single misconfigured switch port can trigger silent **sACN / Dante multicast flooding on 100M links**, an **accidental Layer 2 loop** when an unmanaged switch closes a ring without STP, an **asymmetric or pruned trunk VLAN** that blackholes lighting or audio traffic, or **IGMP snooping enabled with no active querier**. **Design Scout** is an offline-first desktop network topology and protocol sandbox for **Windows, macOS, and Linux** that lets you **test sACN multicast VLANs before show**, **simulate STP root bridge election**, and **find pruned trunk VLANs** deterministically on your laptop before deploying hardware on site.

> **User Manual:** View or download the full illustrated guide in [`USER_MANUAL.pdf`](USER_MANUAL.pdf) (also accessible from the `?` button in the app's top bar).

![Design Scout canvas showing STP, pruned VLAN, and IGMP diagnostic badges with the Issues Drawer open](docs/images/design-scout-canvas.png)

---

## 📦 Download & Install

- **Recommended — All-in-One Suite Manager:** Download [**Scout Launcher**](https://github.com/Tom-McGuire/Net-App-Launcher) from the [**Scout Launcher Releases page**](https://github.com/Tom-McGuire/Net-App-Launcher/releases) to install, launch, and update Design Scout alongside the rest of the Network Suite.
- **Standalone Download:** Grab prebuilt binaries for Windows, macOS, and Linux directly from [**Design-Scout Releases**](https://github.com/Tom-McGuire/Design-Scout/releases).

### Runtime Dependencies & OS Security Notes
- **External Runtime Dependencies:** **None.** Design Scout is 100% offline-first and self-contained — no external drivers, packet-capture libraries, or cloud accounts are required.
- **Windows (SmartScreen):** Releases are independent open-source builds and are not yet signed with a commercial certificate. If Windows SmartScreen appears, click **More info** → **Run anyway**.
- **macOS (Gatekeeper):** Right-click `Design Scout.app`, select **Open**, and confirm the prompt (or run `xattr -c "Design Scout.app"` in Terminal).

---

## 🎬 Catching & Fixing Faults in Seconds

Watch Design Scout highlight a **pruned trunk VLAN** in red, repair it with one click (**Fix Trunk VLAN Symmetry**), and trace sACN multicast streams across the ring to visualize `DELIVERED`, `FLOODED`, and `IGMP PRUNED` paths:

![Design Scout 5-second workflow: fixing a pruned trunk VLAN and tracing sACN multicast streams](docs/images/design-scout-trace-stream.gif)

---

## ✨ What Design Scout Does

### Simulate STP Root Bridge Election & Catch Unprotected Loops
- **Deterministic Root Bridge Election:** Models IEEE 802.1D (STP) and 802.1w (RSTP) Bridge ID election using STP Priority and editable **Bridge MAC** addresses. Click **Randomise MACs** to test tie-breaking when switches share the default `32768` priority.
- **Redundant Ring Blocking & Loop Detection:** Automatically places redundant inter-switch links into `BLK (STP)` state, flags excessive hop depth (`> 6` hops), and highlights **Unprotected Layer 2 Loops** (`LOOP!`) whenever an unmanaged or STP-disabled switch closes a cycle.

### Find Pruned Trunk VLANs & Validate Port Segmentation
- **Switch Faceplate Matrix:** Click any switch port to configure **Access** or **Trunk** mode, Native VLAN, Allowed VLANs, link speed, and PoE state.
- **Visual Canvas Filters:** Filter the topology by **All**, **Trunks** (highlights symmetrically configured trunks), or any custom VLAN displayed with its label (e.g., `Lighting (5)`).
- **Fault Highlighting & One-Click Fix:** Asymmetric or missing VLANs on inter-switch trunks highlight in red with `VLAN X PRUNED` badges, and the Link Inspector provides a one-click **Fix Trunk VLAN Symmetry** action.

### Test sACN, Dante & NDI Multicast VLANs Before Show
- **IGMP Snooping & Querier Solver:** Configure per-VLAN **IGMP Snooping**, **IGMP Querier**, **IGMPv2 / IGMPv3**, and **Drop Unknown Multicast**. Catches snooping-without-querier faults, IGMP version conflicts, Querier/STP-Root splits, and 100M flood risks.
- **Multicast & sACN Flow Tracing:** Map sACN universe ranges (e.g. `1-16` → `239.255.x.x`) or custom multicast IP groups (e.g. Dante/AES67 `239.69.0.1-2`) with quick-pick RX subscription chips and duplicate TX / orphan RX diagnostics.
- **Trace Stream Overlay:** Select a whole VLAN (`All VLAN 20 Streams`), a TX/RX bundle, or an individual universe/group in the **Trace Stream** dropdown to visualize `DELIVERED` (green), `FLOODED` (amber), and `IGMP PRUNED` (dashed muted) paths.

### Physical Port Media, Multi-NIC Endpoints & Resource Budgets
- **RJ45 Copper vs. SFP / Fibre:** Define copper ports (`100M`, `1G`, `2.5G`, `10G`) and fibre slots (`1G SFP`, `10G SFP+`). Cross-wiring copper to fibre flags `MEDIA MISMATCH`, while speed mismatches surface `1G SFP STEP-DOWN` or `100M STEP-DOWN`.
- **Multi-NIC Endpoints:** Configure up to 8 network interfaces per endpoint (mixing RJ45 and SFP/Fibre) and bind TX/RX traffic flows to specific NICs.
- **PoE & Bandwidth Budgets:** Aggregates PoE draw against each switch's PoE watt budget (copper ports only) and estimates link bandwidth utilization across forwarding paths.

### Interactive Design Canvas, Patch Plans & Printable Diagrams
- **Visual Topology Workspace:** Pan and zoom (`45%`–`200%`), right-click to Copy/Paste/Delete, and use 30-step Undo/Redo (`Ctrl+Z` / `Ctrl+Y`). Supports Dark Mode (default for FOH/control rooms) and Light Mode with live Network Suite theme sync.
- **Patch & IP Table + Printable HTML Diagram:** Switch between the **Canvas View** and live-editable **Patch & IP Table** (IP Allocation Plan, Switch Port Patch Sheet, and Cable Run Schedule), or export a single-file printable HTML package combining a vector SVG topology diagram matching your exact canvas layout with cross-referenced `CBL-01`.. cable tables.
- **Built-In Scenarios & Project Files:** Load built-in demos (`Healthy Reference Ring`, `Arbitrary Root & VLAN Blackhole`, `Unmanaged Loop & 100M Flood`) and save/open `.designscout` project files (legacy `.netdesign` files remain supported for backwards compatibility).

---

## 🤖 Headless CLI (`design_scout_cli`) & Automation

Design Scout ships with a pure-Dart `design_scout_cli` worker (and loopback `SuiteControlServer` on port `44113`) for CI pipelines, `scout design ...` integration, and automated topology checks:

```bash
# Run full STP, VLAN, IGMP, multicast, media, and PoE validation
design_scout_cli validate --project show_rig.designscout

# Run targeted deterministic solvers
design_scout_cli simulate stp --project show_rig.designscout
design_scout_cli simulate vlan --project show_rig.designscout --vlan 20
design_scout_cli simulate multicast --project show_rig.designscout --group 239.255.0.1

# Generate vendor-neutral switch CLI configs
design_scout_cli generate-config --project show_rig.designscout --out-dir ./configs

# Export IP plan, patch sheet, cable schedule, SVG diagram, printable HTML, or Markdown
design_scout_cli export-plan --project show_rig.designscout --type html --out patch_sheet.html
```

---

## ⌨️ Keyboard Shortcuts

| Action | Windows / Linux | macOS |
| :--- | :--- | :--- |
| **Copy selected device** | `Ctrl+C` | `Cmd+C` |
| **Paste device** | `Ctrl+V` | `Cmd+V` |
| **Delete selected device or link** | `Delete` / `Backspace` | `Delete` |
| **Undo** | `Ctrl+Z` | `Cmd+Z` |
| **Redo** | `Ctrl+Y` or `Ctrl+Shift+Z` | `Cmd+Shift+Z` |

---

## ⚠️ Engineering Advisory

Design Scout models logical Layer 2 / Layer 3 behaviour (STP, VLANs, IGMP, link speeds, multicast paths, and PoE budgets) to help catch configuration errors early. Real-world installations can involve vendor-specific firmware quirks, optical transceiver compatibility, and physical cabling factors that may require on-site verification and adjustment.

---

## 📖 Documentation

- **User Manual (PDF):** [`USER_MANUAL.pdf`](USER_MANUAL.pdf)
- **Application Specification:** [`SPECIFICATION.md`](SPECIFICATION.md)
- **Physical Media & Multicast Stream Spec:** [`FEATURE_SPECS_MEDIA_AND_STREAMS.md`](FEATURE_SPECS_MEDIA_AND_STREAMS.md)
- **Suite UI & Design Principles:** [`UI_AND_DESIGN_PRINCIPLES.md`](UI_AND_DESIGN_PRINCIPLES.md)

---

## 🚀 Development Quick Start

```bash
# Fetch dependencies
flutter pub get

# Run static analysis and tests
flutter analyze
flutter test

# Run the desktop app on your OS (linux, macos, or windows)
flutter run -d linux

# Build the pure-Dart CLI worker bundle
dart build cli --target=bin/design_scout_cli.dart -o build/cli_linux
```
