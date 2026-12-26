import 'dart:math' as math;

import '../../domain/engine/patch_plan_builder.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/network_link_edge.dart';
import '../../domain/models/topology_project.dart';

/// Exports Patch Sheet, IP Allocation Plan, and Cable Run Schedule tables to
/// CSV, Markdown, and Printable HTML formats.
class PatchPlanExporter {
  const PatchPlanExporter._();

  static String _csvCell(String raw) {
    if (raw.contains(',') || raw.contains('"') || raw.contains('\n')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }

  static String _csvRow(List<String> cells) => cells.map(_csvCell).join(',');

  static String _mdCell(String raw) => raw.replaceAll('|', r'\|').replaceAll('\n', ' ');

  static String _htmlEscape(String raw) => raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String toCsvIpPlan(List<IpAllocationRow> rows) {
    final buf = StringBuffer();
    buf.writeln(
      _csvRow([
        'VLAN',
        'IP Address',
        'Device Name',
        'Interface / NIC',
        'Role / Category',
        'MAC Address',
        'Subnet Status',
      ]),
    );
    for (final r in rows) {
      buf.writeln(
        _csvRow([
          r.vlanLabel,
          r.ipAddress ?? '',
          r.deviceName,
          r.interfaceLabel,
          r.roleCategory,
          r.macAddress ?? '',
          r.status == IpAllocationStatus.ok ? 'OK' : '${r.status.label}: ${r.statusDetail}',
        ]),
      );
    }
    return buf.toString();
  }

  static String toCsvPortPatch(List<SwitchPortPatchRow> rows) {
    final buf = StringBuffer();
    buf.writeln(
      _csvRow([
        'Switch',
        'Port',
        'Port Label',
        'Media',
        'Mode',
        'VLAN(s)',
        'PoE Load (W)',
        'STP State',
        'Connected Device & Remote Port',
      ]),
    );
    for (final r in rows) {
      buf.writeln(
        _csvRow([
          r.switchName,
          'P${r.portNumber}',
          r.portLabel,
          r.mediaLabel,
          r.mode.label,
          r.vlanSummary,
          r.poeLoadWatts > 0 ? r.poeLoadWatts.toStringAsFixed(1) : '0.0',
          r.stpStateLabel,
          r.connectedTo,
        ]),
      );
    }
    return buf.toString();
  }

  static String toCsvCableSchedule(List<CableScheduleRow> rows) {
    final buf = StringBuffer();
    buf.writeln(
      _csvRow([
        'Cable ID',
        'From Device / Port',
        'To Device / Port',
        'Media Type',
        'Negotiated Speed',
        'VLAN / Trunk Summary',
        'PoE',
        'Status',
      ]),
    );
    for (final r in rows) {
      buf.writeln(
        _csvRow([
          r.cableId,
          r.fromDevicePort,
          r.toDevicePort,
          r.mediaTypeLabel,
          r.negotiatedSpeedLabel,
          r.vlanTrunkSummary,
          r.poeLabel,
          r.statusLabel,
        ]),
      );
    }
    return buf.toString();
  }

  static String toMarkdownIpPlan(List<IpAllocationRow> rows) {
    final buf = StringBuffer();
    buf.writeln('| VLAN | IP Address | Device Name | Interface / NIC | Role / Category | MAC Address | Subnet Status |');
    buf.writeln('| :--- | :--- | :--- | :--- | :--- | :--- | :--- |');
    for (final r in rows) {
      buf.writeln(
        '| ${_mdCell(r.vlanLabel)} | ${_mdCell(r.ipAddress ?? '—')} | ${_mdCell(r.deviceName)} | ${_mdCell(r.interfaceLabel)} | ${_mdCell(r.roleCategory)} | ${_mdCell(r.macAddress ?? '—')} | ${_mdCell(r.status.label)} |',
      );
    }
    return buf.toString();
  }

  static String toMarkdownPortPatch(List<SwitchPortPatchRow> rows) {
    final buf = StringBuffer();
    buf.writeln('| Switch | Port | Port Label | Media | Mode | VLAN(s) | PoE (W) | STP | Connected To |');
    buf.writeln('| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |');
    for (final r in rows) {
      buf.writeln(
        '| ${_mdCell(r.switchName)} | P${r.portNumber} | ${_mdCell(r.portLabel.isEmpty ? '—' : r.portLabel)} | ${_mdCell(r.mediaLabel)} | ${_mdCell(r.mode.label)} | ${_mdCell(r.vlanSummary)} | ${r.poeLoadWatts > 0 ? '${r.poeLoadWatts.toStringAsFixed(1)}W' : '—'} | ${_mdCell(r.stpStateLabel)} | ${_mdCell(r.connectedTo)} |',
      );
    }
    return buf.toString();
  }

  static String toMarkdownCableSchedule(List<CableScheduleRow> rows) {
    final buf = StringBuffer();
    buf.writeln('| Cable ID | From Device / Port | To Device / Port | Media Type | Speed | VLAN / Trunk | PoE | Status |');
    buf.writeln('| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |');
    for (final r in rows) {
      buf.writeln(
        '| ${_mdCell(r.cableId)} | ${_mdCell(r.fromDevicePort)} | ${_mdCell(r.toDevicePort)} | ${_mdCell(r.mediaTypeLabel)} | ${_mdCell(r.negotiatedSpeedLabel)} | ${_mdCell(r.vlanTrunkSummary)} | ${_mdCell(r.poeLabel)} | ${_mdCell(r.statusLabel)} |',
      );
    }
    return buf.toString();
  }

  /// Builds an inline, print-ready vector SVG topology diagram matching the
  /// user's exact Canvas layout, with Cable IDs (`CBL-01`...) cross-referenced
  /// to the Cable Run Schedule table.
  static String buildTopologySvg(TopologyProject project) {
    const swW = 268.0;
    const swH = 136.0;
    const epW = 228.0;
    const epH = 98.0;
    const pad = 52.0;

    if (project.switches.isEmpty && project.endpoints.isEmpty) {
      return '<svg viewBox="0 0 600 120" width="100%" class="diagram-svg">'
          '<text x="300" y="64" text-anchor="middle" fill="#64748b" font-size="13">'
          'Empty topology — add switches and endpoints on the Canvas.'
          '</text></svg>';
    }

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    final nodeRects = <String, ({double x, double y, double w, double h})>{};
    final switchIds = <String>{};

    for (final sw in project.switches) {
      switchIds.add(sw.id);
      nodeRects[sw.id] = (x: sw.dx, y: sw.dy, w: swW, h: swH);
      minX = math.min(minX, sw.dx);
      minY = math.min(minY, sw.dy);
      maxX = math.max(maxX, sw.dx + swW);
      maxY = math.max(maxY, sw.dy + swH);
    }
    for (final ep in project.endpoints) {
      nodeRects[ep.id] = (x: ep.dx, y: ep.dy, w: epW, h: epH);
      minX = math.min(minX, ep.dx);
      minY = math.min(minY, ep.dy);
      maxX = math.max(maxX, ep.dx + epW);
      maxY = math.max(maxY, ep.dy + epH);
    }

    final vbX = (minX - pad).floorToDouble();
    final vbY = (minY - pad).floorToDouble();
    final vbW = math.max(400.0, (maxX - minX) + pad * 2).ceilToDouble();
    final vbH = math.max(240.0, (maxY - minY) + pad * 2).ceilToDouble();

    String trunc(String s, int maxLen) =>
        s.length <= maxLen ? s : '${s.substring(0, maxLen - 1)}…';

    // Group parallel links between the same pair of nodes for curve fanning.
    final pairGroups = <String, List<({int index, NetworkLinkEdge link})>>{};
    for (var i = 0; i < project.links.length; i++) {
      final l = project.links[i];
      final key = l.sourceNodeId.compareTo(l.targetNodeId) <= 0
          ? '${l.sourceNodeId}::${l.targetNodeId}'
          : '${l.targetNodeId}::${l.sourceNodeId}';
      pairGroups.putIfAbsent(key, () => []).add((index: i, link: l));
    }

    final svg = StringBuffer();
    svg.writeln(
      '<svg viewBox="${vbX.toStringAsFixed(0)} ${vbY.toStringAsFixed(0)} ${vbW.toStringAsFixed(0)} ${vbH.toStringAsFixed(0)}" width="100%" class="diagram-svg" xmlns="http://www.w3.org/2000/svg">',
    );
    svg.writeln('''  <defs>
    <pattern id="grid" width="32" height="32" patternUnits="userSpaceOnUse">
      <path d="M 32 0 L 0 0 0 32" fill="none" stroke="#e2e8f0" stroke-width="0.7"/>
    </pattern>
  </defs>
  <rect x="${vbX.toStringAsFixed(0)}" y="${vbY.toStringAsFixed(0)}" width="${vbW.toStringAsFixed(0)}" height="${vbH.toStringAsFixed(0)}" fill="url(#grid)"/>''');

    // 1. Render link curves and cable pills underneath node cards.
    for (final group in pairGroups.values) {
      for (var gIdx = 0; gIdx < group.length; gIdx++) {
        final item = group[gIdx];
        final l = item.link;
        final cableId = 'CBL-${(item.index + 1).toString().padLeft(2, '0')}';
        final rA = nodeRects[l.sourceNodeId];
        final rB = nodeRects[l.targetNodeId];
        if (rA == null || rB == null) continue;

        final ax = rA.x + rA.w / 2;
        final ay = rA.y + rA.h / 2;
        final bx = rB.x + rB.w / 2;
        final by = rB.y + rB.h / 2;

        final dx = bx - ax;
        final dy = by - ay;
        final dist = math.sqrt(dx * dx + dy * dy);
        final nx = dist > 0.01 ? -dy / dist : 0.0;
        final ny = dist > 0.01 ? dx / dist : 1.0;
        final offset =
            group.length > 1 ? (gIdx - (group.length - 1) / 2) * 42.0 : 0.0;

        final mx = (ax + bx) / 2 + nx * offset;
        final my = (ay + by) / 2 + ny * offset;

        // Quadratic curve midpoint at t=0.5
        final px = 0.25 * ax + 0.5 * mx + 0.25 * bx;
        final py = 0.25 * ay + 0.5 * my + 0.25 * by;

        final isInterSwitch = switchIds.contains(l.sourceNodeId) &&
            switchIds.contains(l.targetNodeId);
        final isError = l.hasMediaMismatch ||
            l.stpState == LinkStpState.loopUnprotected ||
            l.hasVlanMismatch;
        final isBlocked = l.stpState == LinkStpState.blocking;
        final isWarn = l.hasSpeedStepDown;

        final stroke = isError || isBlocked
            ? '#dc2626'
            : (isWarn
                ? '#d97706'
                : (isInterSwitch ? '#16a34a' : '#0284c7'));
        final dash = (isBlocked || isError) ? ' stroke-dasharray="7 5"' : '';

        svg.writeln(
          '  <path d="M ${ax.toStringAsFixed(1)} ${ay.toStringAsFixed(1)} Q ${mx.toStringAsFixed(1)} ${my.toStringAsFixed(1)} ${bx.toStringAsFixed(1)} ${by.toStringAsFixed(1)}" fill="none" stroke="$stroke" stroke-width="2.4"$dash/>',
        );

        String pillText;
        if (l.hasMediaMismatch) {
          pillText = '$cableId • MEDIA MISMATCH';
        } else if (l.stpState == LinkStpState.loopUnprotected) {
          pillText = '$cableId • LOOP!';
        } else if (isBlocked) {
          pillText = '$cableId • BLK P${l.blockedAtPortNumber ?? ''}';
        } else if (l.hasVlanMismatch) {
          pillText = '$cableId • VLAN MISMATCH';
        } else {
          pillText =
              '$cableId • P${l.sourcePortNumber}↔P${l.targetPortNumber} (${l.negotiatedSpeed.label})';
        }

        final pillW = (pillText.length * 6.0 + 14.0).clamp(70.0, 220.0);
        const pillH = 18.0;
        svg.writeln(
          '  <rect x="${(px - pillW / 2).toStringAsFixed(1)}" y="${(py - pillH / 2).toStringAsFixed(1)}" width="${pillW.toStringAsFixed(1)}" height="$pillH" rx="4" fill="#ffffff" stroke="$stroke" stroke-width="1"/>',
        );
        svg.writeln(
          '  <text x="${px.toStringAsFixed(1)}" y="${(py + 3.5).toStringAsFixed(1)}" text-anchor="middle" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" font-weight="700" fill="$stroke">${_htmlEscape(pillText)}</text>',
        );
      }
    }

    // 2. Render Switch Cards.
    for (final sw in project.switches) {
      final x = sw.dx;
      final y = sw.dy;
      final border = sw.isRootBridge ? '#d97706' : '#0284c7';
      final headerBg = sw.isRootBridge ? '#fffbeb' : '#eff6ff';
      final portsSummary = sw.portSummaryPills.join(' • ');
      final ipMac = [
        if (sw.managementIp != null && sw.managementIp!.trim().isNotEmpty)
          sw.managementIp!.trim(),
        sw.macAddress,
      ].join(' • ');

      svg.writeln(
        '  <g transform="translate(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})">',
      );
      svg.writeln(
        '    <rect x="0" y="0" width="$swW" height="$swH" rx="8" fill="#ffffff" stroke="$border" stroke-width="2"/>',
      );
      svg.writeln(
        '    <path d="M 8 0 H ${swW - 8} Q $swW 0 $swW 8 V 30 H 0 V 8 Q 0 0 8 0 Z" fill="$headerBg"/>',
      );
      svg.writeln(
        '    <line x1="0" y1="30" x2="$swW" y2="30" stroke="#cbd5e1" stroke-width="1"/>',
      );
      svg.writeln(
        '    <text x="10" y="20" font-size="12" font-weight="700" fill="#0f172a">${_htmlEscape(trunc(sw.userLabel, 24))}</text>',
      );
      svg.writeln(
        '    <text x="${swW - 10}" y="19" text-anchor="end" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" font-weight="700" fill="#475569">${sw.isStpActive ? 'PRI ${sw.stpPriority}' : 'NO STP'}</text>',
      );

      var badgeX = 10.0;
      if (sw.isRootBridge) {
        svg.writeln(
          '    <rect x="$badgeX" y="38" width="66" height="17" rx="4" fill="#fef3c7" stroke="#d97706" stroke-width="0.9"/>',
        );
        svg.writeln(
          '    <text x="${badgeX + 33}" y="50" text-anchor="middle" font-size="9" font-weight="700" fill="#92400e">STP ROOT</text>',
        );
        badgeX += 72;
      }
      if (sw.activeQuerierVlans.isNotEmpty) {
        final qList = (sw.activeQuerierVlans.toList()..sort()).join(',');
        final qText = 'IGMP QUERIER (V$qList)';
        final qW = (qText.length * 5.6 + 12.0).clamp(86.0, 174.0);
        svg.writeln(
          '    <rect x="$badgeX" y="38" width="${qW.toStringAsFixed(1)}" height="17" rx="4" fill="#dcfce7" stroke="#16a34a" stroke-width="0.9"/>',
        );
        svg.writeln(
          '    <text x="${(badgeX + qW / 2).toStringAsFixed(1)}" y="50" text-anchor="middle" font-size="9" font-weight="700" fill="#166534">${_htmlEscape(qText)}</text>',
        );
      }

      svg.writeln(
        '    <text x="10" y="74" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" fill="#334155">${_htmlEscape(trunc(portsSummary, 38))}</text>',
      );
      svg.writeln(
        '    <text x="10" y="93" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" fill="#475569">${_htmlEscape(trunc(ipMac, 38))}</text>',
      );
      if (sw.poeBudgetWatts > 0) {
        svg.writeln(
          '    <text x="10" y="114" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" font-weight="600" fill="#0369a1">PoE: ${sw.totalPoeDrawWatts.toStringAsFixed(0)}W / ${sw.poeBudgetWatts}W</text>',
        );
      } else {
        svg.writeln(
          '    <text x="10" y="114" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" fill="#64748b">Ports: ${sw.ports.length} total</text>',
        );
      }
      svg.writeln('  </g>');
    }

    // 3. Render Endpoint Cards.
    for (final ep in project.endpoints) {
      final x = ep.dx;
      final y = ep.dy;
      final ipStr = (ep.ipAddress != null && ep.ipAddress!.trim().isNotEmpty)
          ? ep.ipAddress!.trim()
          : 'No IP';
      final nicSummary = ep.effectivePorts.length == 1
          ? ep.effectivePorts.first.mediaSpeedLabel
          : '${ep.effectivePorts.length} NICs';
      final flowSummary = ep.activeTrafficFlows.isNotEmpty
          ? ep.activeTrafficFlows.first.displayPill
          : ep.category.label;

      svg.writeln(
        '  <g transform="translate(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})">',
      );
      svg.writeln(
        '    <rect x="0" y="0" width="$epW" height="$epH" rx="7" fill="#f8fafc" stroke="#64748b" stroke-width="1.6"/>',
      );
      svg.writeln(
        '    <path d="M 7 0 H ${epW - 7} Q $epW 0 $epW 7 V 26 H 0 V 7 Q 0 0 7 0 Z" fill="#f1f5f9"/>',
      );
      svg.writeln(
        '    <line x1="0" y1="26" x2="$epW" y2="26" stroke="#cbd5e1" stroke-width="1"/>',
      );
      svg.writeln(
        '    <text x="9" y="17" font-size="11" font-weight="700" fill="#0f172a">${_htmlEscape(trunc(ep.userLabel, 26))}</text>',
      );
      svg.writeln(
        '    <text x="9" y="45" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9.5" font-weight="600" fill="#0284c7">${_htmlEscape(nicSummary)}  •  ${_htmlEscape(ipStr)}</text>',
      );
      svg.writeln(
        '    <text x="9" y="65" font-size="9.5" fill="#475569">${_htmlEscape(trunc(flowSummary, 32))}</text>',
      );
      if (ep.totalPoeDrawWatts > 0) {
        svg.writeln(
          '    <text x="9" y="83" font-family="ui-monospace, Menlo, Consolas, monospace" font-size="9" fill="#b45309">PoE Draw: ${ep.totalPoeDrawWatts.toStringAsFixed(1)}W</text>',
        );
      }
      svg.writeln('  </g>');
    }

    svg.writeln('</svg>');
    return svg.toString();
  }

  static String toPrintableHtmlPatchSheet({
    required TopologyProject project,
    required List<IpAllocationRow> ipRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) {
    final topologySvg = buildTopologySvg(project);
    final buf = StringBuffer();
    buf.writeln('''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>Design Scout Patch Sheet — ${_htmlEscape(project.name)}</title>
<style>
  @page { size: A4 landscape; margin: 12mm; }
  body { font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #0f172a; font-size: 9.5pt; margin: 0; padding: 16px; background: #ffffff; }
  .header { display: flex; justify-content: space-between; align-items: baseline; border-bottom: 2px solid #0284c7; padding-bottom: 8px; margin-bottom: 14px; }
  .header h1 { margin: 0; font-size: 16pt; color: #0f172a; }
  .header .meta { font-size: 8.5pt; color: #475569; }
  h2 { font-size: 12pt; color: #0369a1; margin: 16px 0 6px 0; page-break-after: avoid; }
  .diagram-box { border: 1px solid #cbd5e1; border-radius: 8px; padding: 8px; background: #ffffff; margin-bottom: 8px; page-break-inside: avoid; }
  .diagram-svg { display: block; width: 100%; height: auto; max-height: 530px; }
  .legend { display: flex; flex-wrap: wrap; gap: 14px; font-size: 8.5pt; color: #475569; margin: 6px 0 4px 2px; }
  .legend-item { display: inline-flex; align-items: center; gap: 5px; }
  .swatch { display: inline-block; width: 14px; height: 3px; border-radius: 2px; }
  table { width: 100%; border-collapse: collapse; margin-bottom: 14px; font-size: 8.5pt; }
  th, td { border: 1px solid #cbd5e1; padding: 4px 7px; text-align: left; }
  th { background: #f1f5f9; font-weight: 700; }
  .mono { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; }
  .badge { display: inline-block; padding: 1px 6px; border-radius: 4px; font-size: 7.5pt; font-weight: 700; }
  .ok { background: #dcfce7; color: #166534; }
  .warn { background: #fef3c7; color: #92400e; }
  .err { background: #fee2e2; color: #991b1b; }
  .muted { background: #f1f5f9; color: #64748b; }
  .page-break { page-break-before: always; }
</style>
</head>
<body>
<div class="header">
  <h1>Design Scout — System Diagram &amp; Patch Plan: ${_htmlEscape(project.name)}</h1>
  <div class="meta">Switches: ${project.switches.length} &bull; Endpoints: ${project.endpoints.length} &bull; Cables: ${project.links.length}</div>
</div>

<h2>1. System Topology Diagram</h2>
<div class="diagram-box">
$topologySvg
  <div class="legend">
    <span class="legend-item"><span class="swatch" style="background:#16a34a;"></span>Inter-Switch Forwarding</span>
    <span class="legend-item"><span class="swatch" style="background:#0284c7;"></span>Endpoint Access Link</span>
    <span class="legend-item"><span class="swatch" style="background:#d97706;"></span>Speed Step-Down / STP Root</span>
    <span class="legend-item"><span class="swatch" style="background:#dc2626;"></span>STP Blocked / Fault (Dashed)</span>
  </div>
</div>

<div class="page-break"></div>
<h2>2. IP Allocation Plan</h2>
<table>
  <thead><tr><th>VLAN</th><th>IP Address</th><th>Device Name</th><th>Interface / NIC</th><th>Role / Category</th><th>MAC Address</th><th>Status</th></tr></thead>
  <tbody>''');

    for (final r in ipRows) {
      final cls = switch (r.status) {
        IpAllocationStatus.ok => 'ok',
        IpAllocationStatus.duplicateIp => 'err',
        IpAllocationStatus.subnetMismatch => 'warn',
        IpAllocationStatus.missingIp => 'muted',
      };
      buf.writeln(
        '    <tr><td>${_htmlEscape(r.vlanLabel)}</td><td class="mono">${_htmlEscape(r.ipAddress ?? '—')}</td><td>${_htmlEscape(r.deviceName)}</td><td>${_htmlEscape(r.interfaceLabel)}</td><td>${_htmlEscape(r.roleCategory)}</td><td class="mono">${_htmlEscape(r.macAddress ?? '—')}</td><td><span class="badge $cls">${_htmlEscape(r.status.label)}</span></td></tr>',
      );
    }

    buf.writeln('''  </tbody>
</table>

<div class="page-break"></div>
<h2>3. Switch Port Patch Sheet</h2>
<table>
  <thead><tr><th>Switch</th><th>Port</th><th>Port Label</th><th>Media</th><th>Mode</th><th>VLAN(s)</th><th>PoE (W)</th><th>STP</th><th>Connected Device &amp; Remote Port</th></tr></thead>
  <tbody>''');

    for (final r in portRows) {
      final stpCls = r.isBlocking ? 'err' : (r.isConnected ? 'ok' : 'muted');
      buf.writeln(
        '    <tr><td>${_htmlEscape(r.switchName)}</td><td class="mono">P${r.portNumber}</td><td>${_htmlEscape(r.portLabel.isEmpty ? '—' : r.portLabel)}</td><td class="mono">${_htmlEscape(r.mediaLabel)}</td><td>${_htmlEscape(r.mode.label)}</td><td>${_htmlEscape(r.vlanSummary)}</td><td class="mono">${r.poeLoadWatts > 0 ? '${r.poeLoadWatts.toStringAsFixed(1)}W' : '—'}</td><td><span class="badge $stpCls">${_htmlEscape(r.stpStateLabel)}</span></td><td>${_htmlEscape(r.connectedTo)}</td></tr>',
      );
    }

    buf.writeln('''  </tbody>
</table>

<div class="page-break"></div>
<h2>4. Cable Run Schedule</h2>
<table>
  <thead><tr><th>Cable ID</th><th>From Device / Port</th><th>To Device / Port</th><th>Media Type</th><th>Speed</th><th>VLAN / Trunk</th><th>PoE</th><th>Status</th></tr></thead>
  <tbody>''');

    for (final r in cableRows) {
      final cls = r.isError ? 'err' : (r.isWarning ? 'warn' : 'ok');
      buf.writeln(
        '    <tr><td class="mono">${_htmlEscape(r.cableId)}</td><td>${_htmlEscape(r.fromDevicePort)}</td><td>${_htmlEscape(r.toDevicePort)}</td><td>${_htmlEscape(r.mediaTypeLabel)}</td><td class="mono">${_htmlEscape(r.negotiatedSpeedLabel)}</td><td>${_htmlEscape(r.vlanTrunkSummary)}</td><td class="mono">${_htmlEscape(r.poeLabel)}</td><td><span class="badge $cls">${_htmlEscape(r.statusLabel)}</span></td></tr>',
      );
    }

    buf.writeln('''  </tbody>
</table>
</body>
</html>''');
    return buf.toString();
  }
}
