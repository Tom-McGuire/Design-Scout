import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../data/services/patch_plan_exporter.dart';
import '../../../domain/engine/patch_plan_builder.dart';
import '../../theme/app_theme.dart';
import '../sandbox_view_model.dart';

/// Synchronized Patch Sheet, IP Allocation Plan & Cable Run Schedule table view.
class PatchAndIpTableView extends StatefulWidget {
  const PatchAndIpTableView({super.key});

  @override
  State<PatchAndIpTableView> createState() => _PatchAndIpTableViewState();
}

class _PatchAndIpTableViewState extends State<PatchAndIpTableView> {
  int _activeTabIndex = 0; // 0: IP Plan, 1: Switch Ports, 2: Cable Schedule
  int? _ipVlanFilter;
  String _searchQuery = '';
  bool _sortIpAscending = true;
  String? _selectedSwitchIdFilter;
  bool _hideUnusedPorts = false;

  @override
  Widget build(BuildContext context) {
    context.select<SandboxViewModel, int>((vm) => vm.panelRevision);
    final vm = context.read<SandboxViewModel>();

    final allIpRows = PatchPlanBuilder.buildIpAllocationRows(vm.project);
    final filteredIpRows = allIpRows.where((r) {
      if (_ipVlanFilter != null && r.vlanId != _ipVlanFilter) return false;
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return r.deviceName.toLowerCase().contains(q) ||
            (r.ipAddress?.toLowerCase().contains(q) ?? false) ||
            (r.macAddress?.toLowerCase().contains(q) ?? false) ||
            r.vlanLabel.toLowerCase().contains(q) ||
            r.roleCategory.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    if (!_sortIpAscending) {
      filteredIpRows.sort((a, b) => PatchPlanBuilder.compareIpv4(b.ipAddress, a.ipAddress));
    }

    final switchStillExists = _selectedSwitchIdFilter != null &&
        vm.project.switches.any((s) => s.id == _selectedSwitchIdFilter);
    final effectiveSwitchFilter =
        switchStillExists ? _selectedSwitchIdFilter : null;

    final portRows = PatchPlanBuilder.buildSwitchPortPatchRows(
      vm.project,
      switchIdFilter: effectiveSwitchFilter,
      hideUnused: _hideUnusedPorts,
    );
    final cableRows = PatchPlanBuilder.buildCableScheduleRows(vm.project);

    return Container(
      color: AppTheme.scaffoldBg,
      child: Column(
        children: [
          _buildSubTabHeader(
            context,
            vm,
            ipRows: filteredIpRows,
            allIpRows: allIpRows,
            portRows: portRows,
            cableRows: cableRows,
          ),
          _buildTabToolbar(
            context,
            vm,
            effectiveSwitchFilter: effectiveSwitchFilter,
          ),
          Expanded(
            child: switch (_activeTabIndex) {
              0 => _buildIpPlanTable(context, vm, filteredIpRows),
              1 => _buildPortPatchTable(context, vm, portRows),
              _ => _buildCableScheduleTable(cableRows),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSubTabHeader(
    BuildContext context,
    SandboxViewModel vm, {
    required List<IpAllocationRow> ipRows,
    required List<IpAllocationRow> allIpRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) {
    final conflictCount = allIpRows
        .where((r) => r.status == IpAllocationStatus.duplicateIp)
        .length;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _SubTabButton(
              icon: Icons.lan_outlined,
              label: 'IP Allocation Plan (${allIpRows.length})',
              badgeCount: conflictCount,
              badgeColor: AppTheme.error,
              selected: _activeTabIndex == 0,
              onTap: () => setState(() => _activeTabIndex = 0),
            ),
            const SizedBox(width: 6),
            _SubTabButton(
              icon: Icons.grid_view_outlined,
              label: 'Switch Port Patch Sheet (${portRows.length})',
              selected: _activeTabIndex == 1,
              onTap: () => setState(() => _activeTabIndex = 1),
            ),
            const SizedBox(width: 6),
            _SubTabButton(
              icon: Icons.cable_outlined,
              label: 'Cable Run Schedule (${cableRows.length})',
              selected: _activeTabIndex == 2,
              onTap: () => setState(() => _activeTabIndex = 2),
            ),
            const SizedBox(width: 18),
            OutlinedButton.icon(
              onPressed: () => _exportCsv(
                context,
                vm,
                ipRows: ipRows,
                portRows: portRows,
                cableRows: cableRows,
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                side: BorderSide(color: AppTheme.border),
                foregroundColor: AppTheme.textPrimary,
              ),
              icon: Icon(Icons.download_outlined, size: 15, color: AppTheme.accent),
              label: const Text('Export CSV', style: TextStyle(fontSize: 11.5)),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _copyMarkdown(
                context,
                ipRows: ipRows,
                portRows: portRows,
                cableRows: cableRows,
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                side: BorderSide(color: AppTheme.border),
                foregroundColor: AppTheme.textPrimary,
              ),
              icon: Icon(Icons.content_copy, size: 14, color: AppTheme.textSecondary),
              label: const Text('Copy Markdown', style: TextStyle(fontSize: 11.5)),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              onPressed: () => _exportPrintableHtml(
                context,
                vm,
                ipRows: allIpRows,
                portRows: PatchPlanBuilder.buildSwitchPortPatchRows(vm.project),
                cableRows: cableRows,
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              icon: const Icon(Icons.print_outlined, size: 15),
              label: const Text('Printable Patch Sheet', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabToolbar(
    BuildContext context,
    SandboxViewModel vm, {
    required String? effectiveSwitchFilter,
  }) {
    if (_activeTabIndex == 0) {
      final vlans = vm.availableVlanIds;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border(bottom: BorderSide(color: AppTheme.border)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<int?>(
                initialValue: vlans.contains(_ipVlanFilter) ? _ipVlanFilter : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Filter VLAN'),
                dropdownColor: AppTheme.surfaceElevated,
                style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('All VLANs'),
                  ),
                  for (final vId in vlans)
                    DropdownMenuItem<int?>(
                      value: vId,
                      child: Text(
                        vm.formatVlanDisplay(vId),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _ipVlanFilter = v),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 220,
              child: TextField(
                style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Search Device / IP / MAC',
                  prefixIcon: Icon(Icons.search, size: 16),
                ),
                onChanged: (val) => setState(() => _searchQuery = val),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () =>
                  setState(() => _sortIpAscending = !_sortIpAscending),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppTheme.border),
                foregroundColor: AppTheme.textPrimary,
              ),
              icon: Icon(
                _sortIpAscending ? Icons.arrow_upward : Icons.arrow_downward,
                size: 14,
              ),
              label: const Text('Sort IP', style: TextStyle(fontSize: 11.5)),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () => _promptAutoAssignIps(context, vm),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppTheme.accent.withValues(alpha: 0.6)),
                foregroundColor: AppTheme.accent,
              ),
              icon: const Icon(Icons.auto_fix_high, size: 15),
              label: const Text('Auto-Assign IPs', style: TextStyle(fontSize: 11.5)),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () {
                final synced = vm.syncDevicesFromSharedDatabase();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      synced > 0
                          ? 'Synced $synced device${synced == 1 ? '' : 's'} from Shared Device Database.'
                          : 'No matching devices found in Shared Device Database.',
                    ),
                  ),
                );
              },
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppTheme.border),
                foregroundColor: AppTheme.textPrimary,
              ),
              icon: Icon(Icons.sync, size: 15, color: AppTheme.success),
              label: const Text(
                'Sync shared_devices.db',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
      );
    }

    if (_activeTabIndex == 1) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border(bottom: BorderSide(color: AppTheme.border)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String?>(
                initialValue: effectiveSwitchFilter,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Switch Filter'),
                dropdownColor: AppTheme.surfaceElevated,
                style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Switches'),
                  ),
                  for (final sw in vm.project.switches)
                    DropdownMenuItem<String?>(
                      value: sw.id,
                      child: Text(
                        sw.userLabel,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) =>
                    setState(() => _selectedSwitchIdFilter = val),
              ),
            ),
            const SizedBox(width: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _hideUnusedPorts,
                  onChanged: (v) =>
                      setState(() => _hideUnusedPorts = v ?? false),
                ),
                Text(
                  'Hide Unused Ports',
                  style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                ),
              ],
            ),
            const Spacer(),
            Text(
              'Click a Port Label to edit inline, or click Focus to jump to the Canvas.',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Text(
            'Physical cable schedule synchronized live from all topology links.',
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildIpPlanTable(
    BuildContext context,
    SandboxViewModel vm,
    List<IpAllocationRow> rows,
  ) {
    if (rows.isEmpty) {
      return Center(
        child: Text(
          'No switches or endpoints match the current filter.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStatePropertyAll(AppTheme.surfaceHigh),
          dataRowColor: WidgetStatePropertyAll(AppTheme.surface),
          border: TableBorder.all(color: AppTheme.border),
          columns: const [
            DataColumn(label: Text('VLAN')),
            DataColumn(label: Text('IP Address')),
            DataColumn(label: Text('Device Name')),
            DataColumn(label: Text('Interface / NIC')),
            DataColumn(label: Text('Role / Category')),
            DataColumn(label: Text('MAC Address')),
            DataColumn(label: Text('Subnet Status')),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      r.vlanLabel,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _promptEditIp(context, vm, r),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            r.ipAddress ?? 'Assign IP...',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: r.ipAddress != null
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: r.ipAddress != null
                                  ? AppTheme.textPrimary
                                  : AppTheme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.edit_outlined,
                            size: 13,
                            color: AppTheme.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.deviceName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.interfaceLabel,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.roleCategory,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _promptEditMac(context, vm, r),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            r.macAddress ?? 'Set MAC...',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: r.macAddress != null
                                  ? AppTheme.textPrimary
                                  : AppTheme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_outlined,
                            size: 12,
                            color: AppTheme.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Tooltip(
                      message: r.statusDetail,
                      child: _StatusPill(
                        label: r.status.label,
                        color: switch (r.status) {
                          IpAllocationStatus.ok => AppTheme.success,
                          IpAllocationStatus.duplicateIp => AppTheme.error,
                          IpAllocationStatus.subnetMismatch => AppTheme.warning,
                          IpAllocationStatus.missingIp => AppTheme.textMuted,
                        },
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortPatchTable(
    BuildContext context,
    SandboxViewModel vm,
    List<SwitchPortPatchRow> rows,
  ) {
    if (rows.isEmpty) {
      return Center(
        child: Text(
          'No switch ports match the current filter.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStatePropertyAll(AppTheme.surfaceHigh),
          dataRowColor: WidgetStatePropertyAll(AppTheme.surface),
          border: TableBorder.all(color: AppTheme.border),
          columns: const [
            DataColumn(label: Text('Switch')),
            DataColumn(label: Text('Port')),
            DataColumn(label: Text('Port Label')),
            DataColumn(label: Text('Media')),
            DataColumn(label: Text('Mode')),
            DataColumn(label: Text('VLAN(s)')),
            DataColumn(label: Text('PoE (W)')),
            DataColumn(label: Text('STP')),
            DataColumn(label: Text('Connected Device & Remote Port')),
            DataColumn(label: Text('Canvas')),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      r.switchName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      'P${r.portNumber}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _promptEditPortLabel(context, vm, r),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            r.portLabel.isNotEmpty ? r.portLabel : 'Add label...',
                            style: TextStyle(
                              fontSize: 12,
                              color: r.portLabel.isNotEmpty
                                  ? AppTheme.textPrimary
                                  : AppTheme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_outlined,
                            size: 12,
                            color: AppTheme.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.mediaLabel,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.mode.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.vlanSummary,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.poeLoadWatts > 0
                          ? '${r.poeLoadWatts.toStringAsFixed(1)}W'
                          : '—',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: r.poeLoadWatts > 0
                            ? AppTheme.warning
                            : AppTheme.textMuted,
                      ),
                    ),
                  ),
                  DataCell(
                    _StatusPill(
                      label: r.stpStateLabel,
                      color: r.isBlocking
                          ? AppTheme.error
                          : (r.isConnected
                              ? AppTheme.success
                              : AppTheme.textMuted),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.connectedTo,
                      style: TextStyle(
                        fontSize: 12,
                        color: r.isConnected
                            ? AppTheme.textPrimary
                            : AppTheme.textMuted,
                      ),
                    ),
                  ),
                  DataCell(
                    IconButton(
                      tooltip: 'Focus on Canvas',
                      onPressed: () =>
                          vm.focusSwitchPortOnCanvas(r.switchId, r.portNumber),
                      icon: Icon(
                        Icons.my_location,
                        size: 16,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCableScheduleTable(List<CableScheduleRow> rows) {
    if (rows.isEmpty) {
      return Center(
        child: Text(
          'No cables connected in the current topology.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStatePropertyAll(AppTheme.surfaceHigh),
          dataRowColor: WidgetStatePropertyAll(AppTheme.surface),
          border: TableBorder.all(color: AppTheme.border),
          columns: const [
            DataColumn(label: Text('Cable ID')),
            DataColumn(label: Text('From Device / Port')),
            DataColumn(label: Text('To Device / Port')),
            DataColumn(label: Text('Media Type')),
            DataColumn(label: Text('Negotiated Speed')),
            DataColumn(label: Text('VLAN / Trunk Summary')),
            DataColumn(label: Text('PoE')),
            DataColumn(label: Text('Status')),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      r.cableId,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                  DataCell(Text(r.fromDevicePort)),
                  DataCell(Text(r.toDevicePort)),
                  DataCell(
                    Text(
                      r.mediaTypeLabel,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.negotiatedSpeedLabel,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  DataCell(Text(r.vlanTrunkSummary)),
                  DataCell(
                    Text(
                      r.poeLabel,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  DataCell(
                    _StatusPill(
                      label: r.statusLabel,
                      color: r.isError
                          ? AppTheme.error
                          : (r.isWarning ? AppTheme.warning : AppTheme.success),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptEditIp(
    BuildContext context,
    SandboxViewModel vm,
    IpAllocationRow row,
  ) async {
    var draft = row.ipAddress ?? '';
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceElevated,
        title: Text(
          'Edit IPv4 — ${row.deviceName}',
          style: TextStyle(fontSize: 15, color: AppTheme.textPrimary),
        ),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            color: AppTheme.textPrimary,
          ),
          decoration: const InputDecoration(
            labelText: 'IPv4 Address',
            hintText: '10.20.0.50',
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(draft),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated != null) {
      vm.updateDeviceIpFromTable(
        nodeId: row.nodeId,
        isSwitch: row.isSwitch,
        ipAddress: updated,
      );
    }
  }

  Future<void> _promptEditMac(
    BuildContext context,
    SandboxViewModel vm,
    IpAllocationRow row,
  ) async {
    var draft = row.macAddress ?? '';
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceElevated,
        title: Text(
          'Edit MAC — ${row.deviceName}',
          style: TextStyle(fontSize: 15, color: AppTheme.textPrimary),
        ),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            color: AppTheme.textPrimary,
          ),
          decoration: const InputDecoration(
            labelText: 'MAC Address (12 hex digits)',
            hintText: '02:10:00:00:00:10',
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(draft),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated != null) {
      final ok = vm.updateDeviceMacFromTable(
        nodeId: row.nodeId,
        isSwitch: row.isSwitch,
        macAddress: updated,
      );
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invalid MAC address. Enter 12 hex digits.'),
          ),
        );
      }
    }
  }

  Future<void> _promptEditPortLabel(
    BuildContext context,
    SandboxViewModel vm,
    SwitchPortPatchRow row,
  ) async {
    var draft = row.portLabel;
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceElevated,
        title: Text(
          'Edit Port Label — ${row.switchName} P${row.portNumber}',
          style: TextStyle(fontSize: 15, color: AppTheme.textPrimary),
        ),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Port Label',
            hintText: 'e.g. Uplink -> Stage L',
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(draft),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated != null) {
      vm.updatePortLabelFromTable(
        switchId: row.switchId,
        portNumber: row.portNumber,
        customLabel: updated,
      );
    }
  }

  Future<void> _promptAutoAssignIps(
    BuildContext context,
    SandboxViewModel vm,
  ) async {
    final vlans = vm.availableVlanIds;
    var selectedVlan = vlans.contains(_ipVlanFilter)
        ? _ipVlanFilter!
        : (vlans.isNotEmpty ? vlans.first : 1);
    var baseIp = '10.101.$selectedVlan.50';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          backgroundColor: AppTheme.surfaceElevated,
          title: Text(
            'Auto-Assign IPs',
            style: TextStyle(fontSize: 15, color: AppTheme.textPrimary),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: selectedVlan,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Target VLAN'),
                  dropdownColor: AppTheme.surfaceElevated,
                  items: [
                    for (final vId in vlans)
                      DropdownMenuItem<int>(
                        value: vId,
                        child: Text(vm.formatVlanDisplay(vId)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setStateDialog(() {
                        selectedVlan = v;
                        baseIp = '10.101.$v.50';
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: ValueKey('auto-ip-base-$selectedVlan'),
                  initialValue: baseIp,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: AppTheme.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Starting IPv4 Address',
                    hintText: '10.101.20.50',
                  ),
                  onChanged: (v) => baseIp = v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      final count = vm.autoAssignIpsForVlan(
        vlanId: selectedVlan,
        baseIpSpec: baseIp.trim(),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count > 0
                  ? 'Assigned $count sequential IP${count == 1 ? '' : 's'} on VLAN $selectedVlan.'
                  : 'No unassigned endpoints found on VLAN $selectedVlan (or invalid base IP).',
            ),
          ),
        );
      }
    }
  }

  Future<void> _exportCsv(
    BuildContext context,
    SandboxViewModel vm, {
    required List<IpAllocationRow> ipRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) async {
    final (fileName, csv) = switch (_activeTabIndex) {
      0 => ('ip_plan.csv', PatchPlanExporter.toCsvIpPlan(ipRows)),
      1 => ('port_patch_sheet.csv', PatchPlanExporter.toCsvPortPatch(portRows)),
      _ => (
          'cable_schedule.csv',
          PatchPlanExporter.toCsvCableSchedule(cableRows),
        ),
    };
    try {
      final bytes = Uint8List.fromList(utf8.encode(csv));
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Export CSV',
        fileName: fileName,
        bytes: bytes,
      );
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported $fileName.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('CSV export failed: $e')),
        );
      }
    }
  }

  Future<void> _copyMarkdown(
    BuildContext context, {
    required List<IpAllocationRow> ipRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) async {
    final md = switch (_activeTabIndex) {
      0 => PatchPlanExporter.toMarkdownIpPlan(ipRows),
      1 => PatchPlanExporter.toMarkdownPortPatch(portRows),
      _ => PatchPlanExporter.toMarkdownCableSchedule(cableRows),
    };
    await Clipboard.setData(ClipboardData(text: md));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Copied Markdown table to clipboard.')),
      );
    }
  }

  Future<void> _exportPrintableHtml(
    BuildContext context,
    SandboxViewModel vm, {
    required List<IpAllocationRow> ipRows,
    required List<SwitchPortPatchRow> portRows,
    required List<CableScheduleRow> cableRows,
  }) async {
    final html = PatchPlanExporter.toPrintableHtmlPatchSheet(
      project: vm.project,
      ipRows: ipRows,
      portRows: portRows,
      cableRows: cableRows,
    );
    try {
      final slug = vm.project.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      final bytes = Uint8List.fromList(utf8.encode(html));
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Export Printable HTML Patch Sheet',
        fileName: '${slug}_patch_sheet.html',
        bytes: bytes,
      );
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Exported printable HTML patch sheet (open in browser to print/save as PDF).',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('HTML export failed: $e')),
        );
      }
    }
  }
}

class _SubTabButton extends StatelessWidget {
  const _SubTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
    this.badgeColor,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.accent.withValues(alpha: 0.18)
              : AppTheme.surface,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: selected ? AppTheme.accent : AppTheme.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? AppTheme.accent : AppTheme.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppTheme.accent : AppTheme.textPrimary,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: (badgeColor ?? AppTheme.error).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$badgeCount',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: badgeColor ?? AppTheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
