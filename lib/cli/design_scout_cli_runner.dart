import 'dart:async';
import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;

import '../data/services/patch_plan_exporter.dart';
import '../data/services/project_storage_service.dart';
import '../domain/engine/cli_config_generator.dart';
import '../domain/engine/multicast_flow_tracer.dart';
import '../domain/engine/patch_plan_builder.dart';
import '../domain/engine/topology_validator.dart';
import '../domain/models/enums.dart';
import '../domain/models/switch_node_instance.dart';
import '../domain/models/topology_project.dart';
import '../domain/models/validation_issue.dart';

/// Canonical Design Scout version constant shared across CLI and Control Server.
const String designScoutVersion = '0.7.0-beta+1';

/// Pure-Dart CLI runner for **Design Scout** (`design_scout_cli`), providing
/// headless topology validation, STP/VLAN/multicast simulations, vendor-neutral
/// switch CLI config generation, patch/IP/cable/SVG/HTML/Markdown exports, and
/// `gui` control commands against [SuiteControlServer] on port `44113`.
class DesignScoutCliRunner extends SuiteCliRunner {
  DesignScoutCliRunner({
    super.outSink,
    super.errSink,
    super.hasTerminal,
    super.environment,
  }) : super(
         appId: 'design-scout',
         appName: 'Design Scout',
         version: designScoutVersion,
         executableName: 'design_scout_cli',
         description:
             'Design Scout pure-Dart CLI worker — deterministic Layer 2/3 '
             'topology validation, STP/VLAN/multicast simulation, switch CLI '
             'config generation, and patch/IP/cable plan export.',
         defaultControlPort: SuiteControlPorts.designScout,
         supportedModes: const ['headless', 'connect'],
       ) {
    addCommand(_ValidateCommand());
    addCommand(_SimulateCommand());
    addCommand(_GenerateConfigCommand());
    addCommand(_ExportPlanCommand());
    addCommand(_GuiCommand());
  }
}

/// Converts a [ValidationIssue] to the canonical CLI JSON representation.
Map<String, dynamic> validationIssueToCliJson(ValidationIssue issue) {
  return {
    'id': issue.id,
    'severity': issue.severity.name,
    'severityLabel': issue.severity.label,
    'category': issue.category.name,
    'categoryLabel': issue.category.label,
    'title': issue.title,
    'message': issue.message,
    if (issue.recommendation != null) 'recommendation': issue.recommendation,
    if (issue.nodeId != null) 'nodeId': issue.nodeId,
    if (issue.portNumber != null) 'portNumber': issue.portNumber,
    if (issue.linkId != null) 'linkId': issue.linkId,
    if (issue.vlanId != null) 'vlanId': issue.vlanId,
  };
}

/// Builds the full validation payload shared by CLI `validate` and GUI `/results`.
Map<String, dynamic> buildValidationSummaryPayload(
  TopologyProject project,
  ValidationResult validation,
) {
  final rootBridgeIds = validation.rootBridgeIds.toList()..sort();
  final poeBudgetSummary = project.switches
      .map((sw) {
        final budget = sw.poeBudgetWatts;
        final used = sw.totalPoeDrawWatts;
        final utilPct = budget > 0 ? (used / budget) * 100.0 : 0.0;
        return {
          'switchId': sw.id,
          'switchName': sw.userLabel,
          'poeBudgetWatts': budget,
          'usedPoeWatts': double.parse(used.toStringAsFixed(2)),
          'utilizationPct': double.parse(utilPct.toStringAsFixed(1)),
          'overBudget': budget > 0 && used > budget,
        };
      })
      .toList(growable: false);

  final igmpQuerierSummary = project.switches
      .map((sw) {
        final activeVlans = sw.activeQuerierVlans.toList()..sort();
        final configuredVlans = sw.vlanConfigs.entries
            .where((e) => e.value.igmpQuerierEnabled)
            .map((e) => e.key)
            .toList()
          ..sort();
        return {
          'switchId': sw.id,
          'switchName': sw.userLabel,
          'supportsIgmpSnooping': sw.supportsIgmpSnooping,
          'supportsIgmpQuerier': sw.supportsIgmpQuerier,
          'activeQuerierVlans': activeVlans,
          'configuredQuerierVlans': configuredVlans,
        };
      })
      .toList(growable: false);

  return {
    'projectName': project.name,
    'switchCount': project.switches.length,
    'endpointCount': project.endpoints.length,
    'linkCount': project.links.length,
    'valid': validation.criticalCount == 0,
    'isHealthy': validation.isHealthy,
    'errorCount': validation.criticalCount,
    'warningCount': validation.warningCount,
    'infoCount': validation.infoCount,
    'stpRootBridgeId': rootBridgeIds.isNotEmpty ? rootBridgeIds.first : null,
    'stpRootBridgeIds': rootBridgeIds,
    'blockingLinkCount': validation.blockingLinkCount,
    'unprotectedLoopCount': validation.unprotectedLoopCount,
    'issues': validation.issues.map(validationIssueToCliJson).toList(),
    'poeBudgetSummary': poeBudgetSummary,
    'igmpQuerierSummary': igmpQuerierSummary,
  };
}

Future<TopologyProject> _loadProjectOrThrow(String? projectPath) async {
  final trimmed = projectPath?.trim() ?? '';
  if (trimmed.isEmpty) {
    throw const SuiteCliException(
      exitCode: SuiteExitCode.usageError,
      code: 'MISSING_PROJECT',
      message: 'Missing required --project <file.json> option.',
    );
  }
  final file = File(trimmed);
  if (!file.existsSync()) {
    throw SuiteCliException(
      exitCode: SuiteExitCode.runtimeError,
      code: 'PROJECT_NOT_FOUND',
      message: 'Project file does not exist: $trimmed',
    );
  }
  try {
    const storage = ProjectStorageService();
    return await storage.loadProjectFromFile(trimmed);
  } on FormatException catch (e) {
    throw SuiteCliException(
      exitCode: SuiteExitCode.runtimeError,
      code: 'INVALID_PROJECT_JSON',
      message: 'Failed to parse project JSON ($trimmed): ${e.message}',
    );
  } catch (e) {
    throw SuiteCliException(
      exitCode: SuiteExitCode.runtimeError,
      code: 'PROJECT_LOAD_FAILED',
      message: 'Failed to load project ($trimmed): $e',
    );
  }
}

int? _parseOptionalVlan(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = int.tryParse(raw.trim());
  if (parsed == null || parsed < 1 || parsed > 4094) {
    throw SuiteCliException(
      exitCode: SuiteExitCode.usageError,
      code: 'INVALID_VLAN',
      message: 'Invalid --vlan value "$raw". Must be an integer in 1..4094.',
    );
  }
  return parsed;
}

String _sanitizeFileName(String raw) {
  final cleaned = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'switch' : cleaned;
}

// =============================================================================
// validate
// =============================================================================

class _ValidateCommand extends SuiteCliCommand {
  _ValidateCommand() {
    argParser.addOption(
      'project',
      abbr: 'p',
      help: 'Path to a .designscout / .netdesign / .json topology project.',
    );
  }

  @override
  String get name => 'validate';

  @override
  String get description =>
      'Run full TopologyValidator (STP, VLAN, IGMP, multicast, media, PoE, bandwidth).';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    const validator = TopologyValidator();
    final validation = validator.validate(project);
    final payload = buildValidationSummaryPayload(project, validation);

    return emitSuccess(
      payload,
      tableRenderer: (_) {
        final buf = StringBuffer();
        buf.writeln('Project: ${project.name}');
        buf.writeln(
          'Status: ${validation.criticalCount == 0 ? "VALID" : "INVALID"} '
          '(${validation.criticalCount} critical, ${validation.warningCount} warnings, ${validation.infoCount} info)',
        );
        if (validation.issues.isNotEmpty) {
          buf.writeln();
          buf.writeln('${'SEVERITY'.padRight(10)} ${'CAT'.padRight(10)} TITLE');
          buf.writeln('-' * 68);
          for (final issue in validation.issues) {
            buf.writeln(
              '${issue.severity.label.padRight(10)} '
              '${issue.category.label.padRight(10)} ${issue.title}',
            );
          }
        }
        return buf.toString().trimRight();
      },
    );
  }
}

// =============================================================================
// simulate stp | vlan | multicast
// =============================================================================

class _SimulateCommand extends SuiteCliCommand {
  _SimulateCommand() {
    addSubcommand(_SimulateStpCommand());
    addSubcommand(_SimulateVlanCommand());
    addSubcommand(_SimulateMulticastCommand());
  }

  @override
  String get name => 'simulate';

  @override
  String get description =>
      'Run individual deterministic solvers (stp, vlan, multicast).';
}

class _SimulateStpCommand extends SuiteCliCommand {
  _SimulateStpCommand() {
    argParser.addOption(
      'project',
      abbr: 'p',
      help: 'Path to a topology project JSON file.',
    );
  }

  @override
  String get name => 'stp';

  @override
  String get description =>
      'Run STP/RSTP root bridge election and loop/blocking analysis.';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    const validator = TopologyValidator();
    final validation = validator.validate(project);

    final switchesById = {for (final s in project.switches) s.id: s};
    final rootSwitches = project.switches.where((s) => s.isRootBridge).toList()
      ..sort((a, b) => a.compareBridgeId(b));
    final primaryRoot = rootSwitches.isNotEmpty ? rootSwitches.first : null;

    final ports = <Map<String, dynamic>>[];
    final interSwitchLinks = project.links.where(
      (l) =>
          switchesById.containsKey(l.sourceNodeId) &&
          switchesById.containsKey(l.targetNodeId),
    );

    for (final link in interSwitchLinks) {
      final swA = switchesById[link.sourceNodeId]!;
      final swB = switchesById[link.targetNodeId]!;

      String roleFor(SwitchNodeInstance sw, int portNum, SwitchNodeInstance peer) {
        if (link.stpState == LinkStpState.loopUnprotected) {
          return 'unprotected';
        }
        if (link.stpState == LinkStpState.blocking &&
            link.blockedAtNodeId == sw.id &&
            link.blockedAtPortNumber == portNum) {
          return 'alternate';
        }
        if (sw.isRootBridge) return 'designated';
        if (peer.isRootBridge) return 'root';
        return sw.rootPathCost > peer.rootPathCost ? 'root' : 'designated';
      }

      String stateFor(SwitchNodeInstance sw, int portNum) {
        if (link.stpState == LinkStpState.loopUnprotected) {
          return 'loopUnprotected';
        }
        if (link.stpState == LinkStpState.blocking &&
            link.blockedAtNodeId == sw.id &&
            link.blockedAtPortNumber == portNum) {
          return 'blocking';
        }
        return 'forwarding';
      }

      ports.add({
        'switchId': swA.id,
        'switchName': swA.userLabel,
        'portId': 'P${link.sourcePortNumber}',
        'portNumber': link.sourcePortNumber,
        'linkId': link.id,
        'peerNodeId': swB.id,
        'peerPortId': 'P${link.targetPortNumber}',
        'role': roleFor(swA, link.sourcePortNumber, swB),
        'state': stateFor(swA, link.sourcePortNumber),
      });
      ports.add({
        'switchId': swB.id,
        'switchName': swB.userLabel,
        'portId': 'P${link.targetPortNumber}',
        'portNumber': link.targetPortNumber,
        'linkId': link.id,
        'peerNodeId': swA.id,
        'peerPortId': 'P${link.sourcePortNumber}',
        'role': roleFor(swB, link.targetPortNumber, swA),
        'state': stateFor(swB, link.targetPortNumber),
      });
    }

    final stpIssues = validation.issues
        .where((i) => i.category == IssueCategory.stp)
        .map(validationIssueToCliJson)
        .toList();

    return emitSuccess({
      'projectName': project.name,
      'rootBridgeId': primaryRoot?.id,
      'rootBridgeIds': rootSwitches.map((s) => s.id).toList(),
      'rootPriority': primaryRoot?.stpPriority,
      'blockingLinkCount': validation.blockingLinkCount,
      'unprotectedLoopCount': validation.unprotectedLoopCount,
      'switches': project.switches
          .map(
            (sw) => {
              'switchId': sw.id,
              'switchName': sw.userLabel,
              'stpMode': sw.stpMode.name,
              'stpPriority': sw.stpPriority,
              'bridgeIdHex': sw.bridgeIdHex,
              'isRootBridge': sw.isRootBridge,
              'rootPathCost': sw.rootPathCost,
              'hopDepthFromRoot': sw.hopDepthFromRoot,
            },
          )
          .toList(),
      'ports': ports,
      'links': interSwitchLinks
          .map(
            (l) => {
              'linkId': l.id,
              'sourceNodeId': l.sourceNodeId,
              'sourcePortNumber': l.sourcePortNumber,
              'targetNodeId': l.targetNodeId,
              'targetPortNumber': l.targetPortNumber,
              'stpState': l.stpState.name,
              'blockedAtNodeId': l.blockedAtNodeId,
              'blockedAtPortNumber': l.blockedAtPortNumber,
              'negotiatedSpeed': l.negotiatedSpeed.label,
            },
          )
          .toList(),
      'issues': stpIssues,
    });
  }
}

class _SimulateVlanCommand extends SuiteCliCommand {
  _SimulateVlanCommand() {
    argParser
      ..addOption(
        'project',
        abbr: 'p',
        help: 'Path to a topology project JSON file.',
      )
      ..addOption(
        'vlan',
        help: 'Optional VLAN ID (1-4094) to filter results.',
      );
  }

  @override
  String get name => 'vlan';

  @override
  String get description =>
      'Run VLAN trunk symmetry & Layer 2 reachability simulation.';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    final filterVlan = _parseOptionalVlan(argResults!.option('vlan'));

    const validator = TopologyValidator();
    final validation = validator.validate(project);

    final switchesById = {for (final s in project.switches) s.id: s};
    final endpointsById = {for (final e in project.endpoints) e.id: e};
    final attachments = MulticastFlowTracer.buildEndpointAttachments(
      switchesById: switchesById,
      endpointsById: endpointsById,
      links: project.links,
    );

    final allVlanIds = <int>{...project.knownVlans.keys};
    for (final sw in project.switches) {
      allVlanIds.addAll(sw.vlanConfigs.keys);
      for (final port in sw.ports) {
        allVlanIds.add(port.nativeVlan);
        allVlanIds.addAll(port.allowedVlans);
      }
    }
    if (filterVlan != null) {
      allVlanIds
        ..clear()
        ..add(filterVlan);
    }
    final sortedVlans = allVlanIds.toList()..sort();

    final vlanIssues = validation.issues
        .where((i) => i.category == IssueCategory.vlan)
        .toList();

    final vlansJson = <Map<String, dynamic>>[];
    for (final vlanId in sortedVlans) {
      final switchIds = <String>{};
      final endpointIds = <String>{};

      for (final sw in project.switches) {
        final hasPortOnVlan = sw.ports.any(
          (port) => port.permitsVlan(vlanId, switchSupportsVlans: sw.supportsVlans),
        );
        if (hasPortOnVlan || sw.vlanConfigs.containsKey(vlanId)) {
          switchIds.add(sw.id);
        }
      }

      for (final att in attachments.values) {
        if (att.port.permitsVlan(
          vlanId,
          switchSupportsVlans: att.sw.supportsVlans,
        )) {
          endpointIds.add(att.ep.id);
          switchIds.add(att.sw.id);
        }
      }

      final mismatches = vlanIssues
          .where((i) => i.vlanId == vlanId || i.vlanId == null)
          .map(validationIssueToCliJson)
          .toList();

      final reachableNodes = <String>[
        ...(switchIds.toList()..sort()),
        ...(endpointIds.toList()..sort()),
      ];

      vlansJson.add({
        'vlanId': vlanId,
        'vlanName': project.knownVlans[vlanId] ?? 'VLAN $vlanId',
        'reachableNodes': reachableNodes,
        'switchIds': switchIds.toList()..sort(),
        'endpointIds': endpointIds.toList()..sort(),
        'mismatches': mismatches,
      });
    }

    final filteredIssues = vlanIssues
        .where((i) => filterVlan == null || i.vlanId == filterVlan)
        .map(validationIssueToCliJson)
        .toList();

    return emitSuccess({
      'projectName': project.name,
      'vlanFilter': ?filterVlan,
      'vlans': vlansJson,
      'issues': filteredIssues,
    });
  }
}

class _SimulateMulticastCommand extends SuiteCliCommand {
  _SimulateMulticastCommand() {
    argParser
      ..addOption(
        'project',
        abbr: 'p',
        help: 'Path to a topology project JSON file.',
      )
      ..addOption(
        'group',
        help: 'Optional multicast IPv4 group address filter (e.g. 239.255.0.1).',
      );
  }

  @override
  String get name => 'multicast';

  @override
  String get description =>
      'Run IGMP domain & multicast stream path tracing (delivered / flooded / pruned).';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    final groupFilter = argResults!.option('group')?.trim();

    const validator = TopologyValidator();
    final validation = validator.validate(project);

    final endpointsById = {for (final e in project.endpoints) e.id: e};

    final queriers = project.switches
        .where(
          (sw) =>
              sw.activeQuerierVlans.isNotEmpty ||
              sw.vlanConfigs.values.any((c) => c.igmpQuerierEnabled),
        )
        .map((sw) {
          final active = sw.activeQuerierVlans.toList()..sort();
          final configured = sw.vlanConfigs.entries
              .where((e) => e.value.igmpQuerierEnabled)
              .map((e) => e.key)
              .toList()
            ..sort();
          return {
            'switchId': sw.id,
            'switchName': sw.userLabel,
            'activeQuerierVlans': active,
            'configuredQuerierVlans': configured,
          };
        })
        .toList();

    final targets = MulticastFlowTracer.buildTraceTargets(project);
    final flows = <Map<String, dynamic>>[];

    for (final target in targets) {
      if (target.id.startsWith('vlan-all:')) continue;
      if (groupFilter != null &&
          groupFilter.isNotEmpty &&
          !target.multicastIps.contains(groupFilter)) {
        continue;
      }

      MulticastFlowTracer.applyTrace(
        project: project,
        target: target,
      );

      final deliveredLinks = <String>[];
      final floodedPorts = <Map<String, dynamic>>[];
      final prunedLinks = <String>[];
      final receivers = <String>{};

      for (final link in project.links) {
        switch (link.streamTraceState) {
          case LinkStreamTraceState.delivered:
            deliveredLinks.add(link.id);
            if (endpointsById.containsKey(link.sourceNodeId) &&
                link.sourceNodeId != target.sourceEndpointId) {
              receivers.add(link.sourceNodeId);
            }
            if (endpointsById.containsKey(link.targetNodeId) &&
                link.targetNodeId != target.sourceEndpointId) {
              receivers.add(link.targetNodeId);
            }
          case LinkStreamTraceState.flooded:
            floodedPorts.add({
              'linkId': link.id,
              'sourceNodeId': link.sourceNodeId,
              'sourcePortNumber': link.sourcePortNumber,
              'targetNodeId': link.targetNodeId,
              'targetPortNumber': link.targetPortNumber,
            });
          case LinkStreamTraceState.igmpPruned:
            prunedLinks.add(link.id);
          case LinkStreamTraceState.none:
            break;
        }
      }

      final sortedGroups = target.multicastIps.toList()..sort();
      flows.add({
        'id': target.id,
        'label': target.label,
        'vlanId': target.vlanId,
        'protocol': target.protocol.name,
        'group': sortedGroups.isNotEmpty ? sortedGroups.first : null,
        'groups': sortedGroups,
        'source': target.sourceEndpointId,
        'receivers': receivers.toList()..sort(),
        'deliveredLinks': deliveredLinks,
        'floodedPorts': floodedPorts,
        'prunedLinks': prunedLinks,
      });
    }

    final igmpIssues = validation.issues
        .where((i) => i.category == IssueCategory.igmp)
        .map(validationIssueToCliJson)
        .toList();

    return emitSuccess({
      'projectName': project.name,
      if (groupFilter != null && groupFilter.isNotEmpty)
        'groupFilter': groupFilter,
      'queriers': queriers,
      'flows': flows,
      'issues': igmpIssues,
    });
  }
}

// =============================================================================
// generate-config
// =============================================================================

class _GenerateConfigCommand extends SuiteCliCommand {
  _GenerateConfigCommand() {
    argParser
      ..addOption(
        'project',
        abbr: 'p',
        help: 'Path to a topology project JSON file.',
      )
      ..addOption(
        'switch',
        help: 'Optional switch ID or display name filter (case-insensitive).',
      )
      ..addOption(
        'out-dir',
        help: 'Optional output directory to write per-switch .cfg files.',
      );
  }

  @override
  String get name => 'generate-config';

  @override
  String get description =>
      'Generate vendor-neutral switch CLI reference configurations.';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    final switchFilter = argResults!.option('switch')?.trim();
    final outDirPath = argResults!.option('out-dir')?.trim();

    // Validate first so ROOT BRIDGE and ACTIVE QUERIER annotations are populated.
    const TopologyValidator().validate(project);

    var targetSwitches = project.switches;
    if (switchFilter != null && switchFilter.isNotEmpty) {
      final lower = switchFilter.toLowerCase();
      targetSwitches = project.switches
          .where(
            (sw) =>
                sw.id.toLowerCase() == lower ||
                sw.userLabel.toLowerCase() == lower,
          )
          .toList();
      if (targetSwitches.isEmpty) {
        return emitFailure(
          exitCode: SuiteExitCode.runtimeError,
          code: 'SWITCH_NOT_FOUND',
          message: 'No switch matching "$switchFilter" in project "${project.name}".',
        );
      }
    }

    Directory? outDir;
    if (outDirPath != null && outDirPath.isNotEmpty) {
      outDir = Directory(outDirPath);
      if (!outDir.existsSync()) {
        outDir.createSync(recursive: true);
      }
    }

    final configs = <Map<String, dynamic>>[];
    for (final sw in targetSwitches) {
      final configText = CliConfigGenerator.generate(sw);
      String? outputFile;
      if (outDir != null) {
        final fileName = '${_sanitizeFileName(sw.userLabel)}.cfg';
        final file = File(p.join(outDir.path, fileName));
        await file.writeAsString(configText);
        outputFile = file.path;
      }
      configs.add({
        'switchId': sw.id,
        'switchName': sw.userLabel,
        'vendor': 'vendor-neutral',
        'configText': configText,
        'outputFile': outputFile,
      });
    }

    return emitSuccess({
      'projectName': project.name,
      'count': configs.length,
      'configs': configs,
    });
  }
}

// =============================================================================
// export-plan
// =============================================================================

class _ExportPlanCommand extends SuiteCliCommand {
  _ExportPlanCommand() {
    argParser
      ..addOption(
        'project',
        abbr: 'p',
        help: 'Path to a topology project JSON file.',
      )
      ..addOption(
        'type',
        allowed: const ['ip', 'patch', 'cable', 'svg', 'html', 'markdown'],
        help: 'Plan export type: ip, patch, cable, svg, html, or markdown.',
      )
      ..addOption(
        'out',
        abbr: 'o',
        help: 'Optional output file path to write the exported plan.',
      );
  }

  @override
  String get name => 'export-plan';

  @override
  String get description =>
      'Export IP plan, switch port patch sheet, cable schedule, SVG diagram, HTML, or Markdown.';

  @override
  Future<int> run() async {
    final project = await _loadProjectOrThrow(argResults!.option('project'));
    final exportType = argResults!.option('type')?.trim();
    if (exportType == null || exportType.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'MISSING_EXPORT_TYPE',
        message:
            'Missing required --type <ip|patch|cable|svg|html|markdown> option.',
      );
    }
    final outPath = argResults!.option('out')?.trim();

    const validator = TopologyValidator();
    final validation = validator.validate(project);

    final ipRows = PatchPlanBuilder.buildIpAllocationRows(project);
    final patchRows = PatchPlanBuilder.buildSwitchPortPatchRows(project);
    final cableRows = PatchPlanBuilder.buildCableScheduleRows(project);

    late final String content;
    late final int rowCount;
    switch (exportType) {
      case 'ip':
        content = PatchPlanExporter.toCsvIpPlan(ipRows);
        rowCount = ipRows.length;
      case 'patch':
        content = PatchPlanExporter.toCsvPortPatch(patchRows);
        rowCount = patchRows.length;
      case 'cable':
        content = PatchPlanExporter.toCsvCableSchedule(cableRows);
        rowCount = cableRows.length;
      case 'svg':
        content = PatchPlanExporter.buildTopologySvg(project);
        rowCount = project.switches.length + project.endpoints.length;
      case 'html':
        content = PatchPlanExporter.toPrintableHtmlPatchSheet(
          project: project,
          ipRows: ipRows,
          portRows: patchRows,
          cableRows: cableRows,
        );
        rowCount = ipRows.length + patchRows.length + cableRows.length;
      case 'markdown':
        const storage = ProjectStorageService();
        final buf = StringBuffer()
          ..writeln(storage.buildMarkdownValidationReport(project, validation))
          ..writeln()
          ..writeln('## IP Allocation Plan')
          ..writeln(PatchPlanExporter.toMarkdownIpPlan(ipRows))
          ..writeln('## Switch Port Patch Sheet')
          ..writeln(PatchPlanExporter.toMarkdownPortPatch(patchRows))
          ..writeln('## Cable Run Schedule')
          ..writeln(PatchPlanExporter.toMarkdownCableSchedule(cableRows));
        content = buf.toString();
        rowCount = ipRows.length + patchRows.length + cableRows.length;
      default:
        return emitFailure(
          exitCode: SuiteExitCode.usageError,
          code: 'INVALID_EXPORT_TYPE',
          message: 'Unsupported export type: $exportType',
        );
    }

    String? outputFile;
    if (outPath != null && outPath.isNotEmpty) {
      final file = File(outPath);
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      await file.writeAsString(content);
      outputFile = file.path;
    }

    return emitSuccess({
      'projectName': project.name,
      'type': exportType,
      'outputFile': outputFile,
      'rowCount': rowCount,
      'byteLength': content.length,
      if (outputFile == null) 'content': content,
    });
  }
}

// =============================================================================
// gui status | results | shutdown
// =============================================================================

class _GuiCommand extends SuiteCliCommand {
  _GuiCommand() {
    addSubcommand(
      _GuiActionSubcommand('status', 'Query GET /status on running GUI instance.'),
    );
    addSubcommand(
      _GuiActionSubcommand(
        'results',
        'Query GET /results on running GUI instance.',
      ),
    );
    addSubcommand(
      _GuiActionSubcommand(
        'shutdown',
        'Send POST /shutdown to running GUI instance.',
      ),
    );
  }

  @override
  String get name => 'gui';

  @override
  String get description =>
      'Inspect or shut down a running Design Scout GUI instance (port 44113).';
}

class _GuiActionSubcommand extends SuiteCliCommand {
  _GuiActionSubcommand(this.name, this.description);

  @override
  final String name;

  @override
  final String description;

  @override
  String get executionMode => 'connect';

  @override
  Future<int> run() async {
    final client = SuiteControlClient.resolve(
      appIdOrAlias: 'design-scout',
      hostOverride: suiteRunner.controlHost,
      portOverride: suiteRunner.controlPortOption,
      tokenOverride: suiteRunner.controlToken,
      timeout: suiteRunner.timeoutDuration ?? const Duration(seconds: 5),
    );

    final SuiteCliEnvelope response;
    switch (name) {
      case 'status':
        response = await client.getStatus();
      case 'results':
        response = await client.getResults();
      case 'shutdown':
        response = await client.shutdown();
      default:
        return emitFailure(
          exitCode: SuiteExitCode.usageError,
          code: 'UNKNOWN_SUBCOMMAND',
          message: 'Unknown gui subcommand: $name',
        );
    }

    if (!response.ok) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: response.error?.code ?? 'CONTROL_ERROR',
        message: response.error?.message ?? 'Control server returned error.',
        data: response.data,
      );
    }

    return emitSuccess(response.data);
  }
}
