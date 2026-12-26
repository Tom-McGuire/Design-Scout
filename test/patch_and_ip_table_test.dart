import 'package:design_scout/data/services/device_templates.dart';
import 'package:design_scout/data/services/patch_plan_exporter.dart';
import 'package:design_scout/data/services/suite_theme_service.dart';
import 'package:design_scout/domain/engine/patch_plan_builder.dart';
import 'package:design_scout/main.dart';
import 'package:design_scout/ui/features/sandbox_view_model.dart';
import 'package:design_scout/ui/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('PatchPlanBuilder & PatchPlanExporter', () {
    test('sorts IPv4 addresses numerically and places missing IPs last', () {
      final ips = ['10.20.0.100', null, '10.20.0.2', '10.20.0.10', ''];
      ips.sort(PatchPlanBuilder.compareIpv4);
      expect(ips.take(3).toList(), ['10.20.0.2', '10.20.0.10', '10.20.0.100']);
      expect(PatchPlanBuilder.tryParseIpv4(ips[3]), isNull);
    });

    test('detects duplicate IPs, missing IPs, and cross-VLAN subnet mismatches', () {
      final vm = SandboxViewModel(
        initialProject: DeviceTemplates.healthyReferenceRingDemo(),
      );

      // Set duplicate IP on Stage Right sACN Node matching Main Lighting Console (10.20.0.10)
      vm.updateDeviceIpFromTable(
        nodeId: 'ep-node-r',
        isSwitch: false,
        ipAddress: '10.20.0.10',
      );
      // Clear IP on Stage Left sACN Node -> MISSING IP
      vm.updateDeviceIpFromTable(
        nodeId: 'ep-node-l',
        isSwitch: false,
        ipAddress: '',
      );
      // Put FOH Mix Engine on a mismatched /24 subnet on VLAN 30
      vm.updateDeviceIpFromTable(
        nodeId: 'ep-foh-audio',
        isSwitch: false,
        ipAddress: '192.168.99.5',
      );

      final rows = PatchPlanBuilder.buildIpAllocationRows(vm.project);
      final consoleRow = rows.firstWhere((r) => r.nodeId == 'ep-console');
      final nodeRRow = rows.firstWhere((r) => r.nodeId == 'ep-node-r');
      final nodeLRow = rows.firstWhere((r) => r.nodeId == 'ep-node-l');

      expect(consoleRow.status, IpAllocationStatus.duplicateIp);
      expect(nodeRRow.status, IpAllocationStatus.duplicateIp);
      expect(nodeLRow.status, IpAllocationStatus.missingIp);
    });

    test('auto-assigns sequential IPs skipping used addresses and supports Undo', () {
      final vm = SandboxViewModel(
        initialProject: DeviceTemplates.healthyReferenceRingDemo(),
      );

      // Clear IPs on ep-node-l and ep-node-r (both on VLAN 20)
      vm.updateDeviceIpFromTable(
        nodeId: 'ep-node-l',
        isSwitch: false,
        ipAddress: '',
      );
      vm.updateDeviceIpFromTable(
        nodeId: 'ep-node-r',
        isSwitch: false,
        ipAddress: '',
      );
      // Main Lighting Console is 10.20.0.10 -> starting at 10.20.0.10+ should skip .10 and assign .11 and .12
      final assigned = vm.autoAssignIpsForVlan(
        vlanId: 20,
        baseIpSpec: '10.20.0.10+',
      );
      expect(assigned, 2);

      final nodeL =
          vm.project.endpoints.firstWhere((e) => e.id == 'ep-node-l');
      final nodeR =
          vm.project.endpoints.firstWhere((e) => e.id == 'ep-node-r');
      expect({nodeL.ipAddress, nodeR.ipAddress}, {'10.20.0.11', '10.20.0.12'});

      // Undo reverts the batch auto-assign
      expect(vm.undo(), isTrue);
      final nodeLAfterUndo =
          vm.project.endpoints.firstWhere((e) => e.id == 'ep-node-l');
      expect(nodeLAfterUndo.ipAddress, isNull);
    });

    test('exports CSV, Markdown, and Printable HTML patch sheets cleanly', () {
      final vm = SandboxViewModel(
        initialProject: DeviceTemplates.healthyReferenceRingDemo(),
      );
      final ipRows = PatchPlanBuilder.buildIpAllocationRows(vm.project);
      final portRows = PatchPlanBuilder.buildSwitchPortPatchRows(vm.project);
      final cableRows = PatchPlanBuilder.buildCableScheduleRows(vm.project);

      final ipCsv = PatchPlanExporter.toCsvIpPlan(ipRows);
      expect(ipCsv, contains('VLAN,IP Address,Device Name'));
      expect(ipCsv, contains('10.20.0.10'));

      final portMd = PatchPlanExporter.toMarkdownPortPatch(portRows);
      expect(portMd, contains('| Switch | Port | Port Label |'));
      expect(portMd, contains('FOH Core Switch A'));

      final cableCsv = PatchPlanExporter.toCsvCableSchedule(cableRows);
      expect(cableCsv, contains('CBL-01'));

      final html = PatchPlanExporter.toPrintableHtmlPatchSheet(
        project: vm.project,
        ipRows: ipRows,
        portRows: portRows,
        cableRows: cableRows,
      );
      expect(html, contains('Design Scout — System Diagram &amp; Patch Plan'));
      expect(html, contains('1. System Topology Diagram'));
      expect(html, contains('<svg viewBox='));
      expect(html, contains('STP ROOT'));
      expect(html, contains('CBL-01'));
      expect(html, contains('2. IP Allocation Plan'));
      expect(html, contains('3. Switch Port Patch Sheet'));
      expect(html, contains('4. Cable Run Schedule'));
    });
  });

  testWidgets(
    'Switches between Canvas View and Patch & IP Table with two-way live edits and Focus on Canvas',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        AppTheme.isDark = true;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final themeService = SuiteThemeService(customDbPath: ':memory:');
      addTearDown(themeService.dispose);

      await tester.pumpWidget(
        DesignScoutApp(
          themeService: themeService,
          showStartupAdvisory: false,
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Patch & IP Table view
      expect(find.text('Patch & IP Table'), findsOneWidget);
      await tester.tap(find.text('Patch & IP Table'));
      await tester.pumpAndSettle();

      expect(find.textContaining('IP Allocation Plan'), findsOneWidget);
      expect(find.text('10.20.0.10'), findsOneWidget);

      // Edit Main Lighting Console IP from 10.20.0.10 -> 10.20.0.55
      await tester.tap(find.text('10.20.0.10'));
      await tester.pumpAndSettle();
      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogField, '10.20.0.55');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('10.20.0.55'), findsOneWidget);

      // Switch to Switch Port Patch Sheet tab & toggle Hide Unused Ports
      await tester.tap(find.textContaining('Switch Port Patch Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Hide Unused Ports'), findsOneWidget);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();

      // Switch to Cable Run Schedule tab
      await tester.tap(find.textContaining('Cable Run Schedule'));
      await tester.pumpAndSettle();
      expect(find.text('CBL-01'), findsOneWidget);

      // Switch back to Switch Port Patch Sheet and click Focus on Canvas
      await tester.tap(find.textContaining('Switch Port Patch Sheet'));
      await tester.pumpAndSettle();
      final focusBtn = find.byTooltip('Focus on Canvas').first;
      await tester.ensureVisible(focusBtn);
      await tester.pumpAndSettle();
      await tester.tap(focusBtn);
      await tester.pumpAndSettle();

      // Back on Canvas View, and edited IP 10.20.0.55 is reflected live on the canvas card!
      expect(find.text('10.20.0.55'), findsOneWidget);

      // Ctrl+Z undoes the IP edit back to 10.20.0.10
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('10.20.0.10'), findsOneWidget);
    },
  );
}
