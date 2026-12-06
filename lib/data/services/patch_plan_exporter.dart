import '../../domain/engine/patch_plan_builder.dart';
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

  static String toPrintableHtmlPatchSheet({
    required TopologyProject project,
    required List<IpAllocationRow> ipRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) {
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
  h2 { font-size: 12pt; color: #0369a1; margin: 18px 0 6px 0; page-break-after: avoid; }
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
  <h1>Design Scout — Patch &amp; IP Plan: ${_htmlEscape(project.name)}</h1>
  <div class="meta">Switches: ${project.switches.length} &bull; Endpoints: ${project.endpoints.length} &bull; Cables: ${project.links.length}</div>
</div>

<h2>1. IP Allocation Plan</h2>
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
<h2>2. Switch Port Patch Sheet</h2>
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
<h2>3. Cable Run Schedule</h2>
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
