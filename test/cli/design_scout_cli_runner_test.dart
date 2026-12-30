import 'dart:convert';
import 'dart:io';

import 'package:design_scout/cli/design_scout_cli_runner.dart';
import 'package:design_scout/data/services/device_templates.dart';
import 'package:design_scout/data/services/project_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;

Future<({int code, Map<String, dynamic> envelope, String stderrText})>
    _runCli(List<String> args) async {
  final outBuf = StringBuffer();
  final errBuf = StringBuffer();
  final runner = DesignScoutCliRunner(
    outSink: outBuf,
    errSink: errBuf,
    hasTerminal: false,
  );
  final code = await runner.run(args);
  final rawOut = outBuf.toString().trim();
  final decoded = rawOut.isNotEmpty
      ? Map<String, dynamic>.from(jsonDecode(rawOut) as Map)
      : <String, dynamic>{};
  return (code: code, envelope: decoded, stderrText: errBuf.toString());
}

void main() {
  late Directory tempDir;
  late String healthyPath;
  late String brokenPath;
  late String loopPath;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('design_scout_cli_test_');
    const storage = ProjectStorageService();
    healthyPath = p.join(tempDir.path, 'healthy.json');
    brokenPath = p.join(tempDir.path, 'broken.json');
    loopPath = p.join(tempDir.path, 'loop.json');

    await storage.saveProjectToFile(
      DeviceTemplates.healthyReferenceRingDemo(),
      healthyPath,
    );
    await storage.saveProjectToFile(
      DeviceTemplates.brokenRingFaultDemo(),
      brokenPath,
    );
    await storage.saveProjectToFile(
      DeviceTemplates.unmanagedLoopAndBroadcastDemo(),
      loopPath,
    );
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('version and capabilities return deterministic SuiteCliEnvelope', () async {
    final ver = await _runCli(['version']);
    expect(ver.code, SuiteExitCode.ok);
    expect(ver.envelope['ok'], isTrue);
    expect(ver.envelope['appId'], 'design-scout');
    expect(ver.envelope['version'], designScoutVersion);

    final cap = await _runCli(['capabilities']);
    expect(cap.code, SuiteExitCode.ok);
    expect(cap.envelope['ok'], isTrue);
    final data = cap.envelope['data'] as Map<String, dynamic>;
    expect(data['defaultControlPort'], SuiteControlPorts.designScout);
    final commandNames = (data['commands'] as List)
        .cast<Map<String, dynamic>>()
        .map((c) => c['name'])
        .toList();
    expect(
      commandNames,
      containsAll(['validate', 'simulate', 'generate-config', 'export-plan', 'gui']),
    );
  });

  test('validate distinguishes healthy vs faulty topologies', () async {
    final healthy = await _runCli(['validate', '--project', healthyPath]);
    expect(healthy.code, SuiteExitCode.ok);
    expect(healthy.envelope['ok'], isTrue);
    final healthyData = healthy.envelope['data'] as Map<String, dynamic>;
    expect(healthyData['valid'], isTrue);
    expect(healthyData['errorCount'], 0);
    expect(healthyData['stpRootBridgeId'], isNotNull);
    expect(healthyData['poeBudgetSummary'], isList);
    expect(healthyData['igmpQuerierSummary'], isList);

    final loop = await _runCli(['validate', '--project', loopPath]);
    expect(loop.code, SuiteExitCode.ok);
    final loopData = loop.envelope['data'] as Map<String, dynamic>;
    expect(loopData['valid'], isFalse);
    expect(loopData['errorCount'], greaterThan(0));
    expect(loopData['unprotectedLoopCount'], greaterThan(0));
  });

  test('validate reports usage error when --project is missing or nonexistent', () async {
    final missing = await _runCli(['validate']);
    expect(missing.code, SuiteExitCode.usageError);
    expect(missing.envelope['ok'], isFalse);

    final notFound = await _runCli([
      'validate',
      '--project',
      p.join(tempDir.path, 'does_not_exist.json'),
    ]);
    expect(notFound.code, SuiteExitCode.runtimeError);
    expect(notFound.envelope['ok'], isFalse);
  });

  test('simulate stp returns root bridge and port states', () async {
    final res = await _runCli(['simulate', 'stp', '--project', healthyPath]);
    expect(res.code, SuiteExitCode.ok);
    final data = res.envelope['data'] as Map<String, dynamic>;
    expect(data['rootBridgeId'], isNotNull);
    expect(data['rootPriority'], isA<int>());
    expect(data['ports'], isList);
    expect((data['ports'] as List), isNotEmpty);
  });

  test('simulate vlan supports full and single-VLAN filtering', () async {
    final all = await _runCli(['simulate', 'vlan', '--project', brokenPath]);
    expect(all.code, SuiteExitCode.ok);
    final allData = all.envelope['data'] as Map<String, dynamic>;
    expect((allData['vlans'] as List), isNotEmpty);

    final filtered = await _runCli([
      'simulate',
      'vlan',
      '--project',
      brokenPath,
      '--vlan',
      '20',
    ]);
    expect(filtered.code, SuiteExitCode.ok);
    final filteredData = filtered.envelope['data'] as Map<String, dynamic>;
    final vlans = filteredData['vlans'] as List;
    expect(vlans.length, 1);
    expect((vlans.first as Map)['vlanId'], 20);
  });

  test('simulate multicast returns queriers and traced flows', () async {
    final res = await _runCli([
      'simulate',
      'multicast',
      '--project',
      healthyPath,
    ]);
    expect(res.code, SuiteExitCode.ok);
    final data = res.envelope['data'] as Map<String, dynamic>;
    expect((data['queriers'] as List), isNotEmpty);
    expect((data['flows'] as List), isNotEmpty);
  });

  test('generate-config outputs configs and writes files to --out-dir', () async {
    final outDir = p.join(tempDir.path, 'cfgs');
    final res = await _runCli([
      'generate-config',
      '--project',
      healthyPath,
      '--out-dir',
      outDir,
    ]);
    expect(res.code, SuiteExitCode.ok);
    final data = res.envelope['data'] as Map<String, dynamic>;
    final configs = data['configs'] as List;
    expect(configs, isNotEmpty);
    for (final entry in configs.cast<Map<String, dynamic>>()) {
      expect(entry['configText'], contains('spanning-tree mode'));
      final filePath = entry['outputFile'] as String?;
      expect(filePath, isNotNull);
      expect(File(filePath!).existsSync(), isTrue);
    }
  });

  test('export-plan supports ip, patch, cable, svg, html, and markdown', () async {
    for (final type in const ['ip', 'patch', 'cable', 'svg', 'html', 'markdown']) {
      final outPath = p.join(tempDir.path, 'export_$type.out');
      final res = await _runCli([
        'export-plan',
        '--project',
        healthyPath,
        '--type',
        type,
        '--out',
        outPath,
      ]);
      expect(res.code, SuiteExitCode.ok, reason: 'export-plan --type $type failed');
      final data = res.envelope['data'] as Map<String, dynamic>;
      expect(data['type'], type);
      expect(data['outputFile'], outPath);
      expect(File(outPath).existsSync(), isTrue);
      expect(File(outPath).lengthSync(), greaterThan(20));
    }
  });

  test('gui status and results talk to SuiteControlServer on loopback', () async {
    final server = SuiteControlServer(
      appId: 'design-scout',
      version: designScoutVersion,
      port: 0,
      host: '127.0.0.1',
      mode: 'gui',
      onStatus: () => {'projectName': 'Test Rig', 'valid': true},
      onResults: () => {'errorCount': 0, 'issues': const []},
    );
    await server.start();
    try {
      final statusRes = await _runCli([
        '--control-port',
        '${server.boundPort}',
        'gui',
        'status',
      ]);
      expect(statusRes.code, SuiteExitCode.ok);
      expect((statusRes.envelope['data'] as Map)['projectName'], 'Test Rig');

      final resultsRes = await _runCli([
        '--control-port',
        '${server.boundPort}',
        'gui',
        'results',
      ]);
      expect(resultsRes.code, SuiteExitCode.ok);
      expect((resultsRes.envelope['data'] as Map)['errorCount'], 0);
    } finally {
      await server.stop();
    }
  });
}
