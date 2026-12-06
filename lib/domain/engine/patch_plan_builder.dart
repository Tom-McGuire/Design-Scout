import '../models/enums.dart';
import '../models/network_link_edge.dart';
import '../models/topology_project.dart';
import 'multicast_flow_tracer.dart';

enum IpAllocationStatus {
  ok('OK'),
  duplicateIp('DUPLICATE IP'),
  missingIp('MISSING IP'),
  subnetMismatch('SUBNET MISMATCH');

  const IpAllocationStatus(this.label);
  final String label;
}

class IpAllocationRow {
  const IpAllocationRow({
    required this.nodeId,
    required this.isSwitch,
    this.portNumber,
    required this.vlanId,
    required this.vlanLabel,
    required this.ipAddress,
    required this.deviceName,
    required this.interfaceLabel,
    required this.roleCategory,
    required this.macAddress,
    required this.status,
    required this.statusDetail,
  });

  final String nodeId;
  final bool isSwitch;
  final int? portNumber;
  final int? vlanId;
  final String vlanLabel;
  final String? ipAddress;
  final String deviceName;
  final String interfaceLabel;
  final String roleCategory;
  final String? macAddress;
  final IpAllocationStatus status;
  final String statusDetail;
}

class SwitchPortPatchRow {
  const SwitchPortPatchRow({
    required this.switchId,
    required this.switchName,
    required this.portNumber,
    required this.portLabel,
    required this.mediaLabel,
    required this.mode,
    required this.vlanSummary,
    required this.poeLoadWatts,
    required this.stpStateLabel,
    required this.connectedTo,
    required this.isConnected,
    required this.isBlocking,
  });

  final String switchId;
  final String switchName;
  final int portNumber;
  final String portLabel;
  final String mediaLabel;
  final SwitchPortMode mode;
  final String vlanSummary;
  final double poeLoadWatts;
  final String stpStateLabel;
  final String connectedTo;
  final bool isConnected;
  final bool isBlocking;
}

class CableScheduleRow {
  const CableScheduleRow({
    required this.cableId,
    required this.linkId,
    required this.fromDevicePort,
    required this.toDevicePort,
    required this.mediaTypeLabel,
    required this.negotiatedSpeedLabel,
    required this.vlanTrunkSummary,
    required this.poeLabel,
    required this.statusLabel,
    required this.isWarning,
    required this.isError,
  });

  final String cableId;
  final String linkId;
  final String fromDevicePort;
  final String toDevicePort;
  final String mediaTypeLabel;
  final String negotiatedSpeedLabel;
  final String vlanTrunkSummary;
  final String poeLabel;
  final String statusLabel;
  final bool isWarning;
  final bool isError;
}

/// Builds synchronized IP Allocation, Switch Port Patch Sheet, and Cable Run
/// Schedule tables from a [TopologyProject].
class PatchPlanBuilder {
  const PatchPlanBuilder._();

  /// Parses an IPv4 string into a 32-bit unsigned integer, or returns `null`.
  static int? tryParseIpv4(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().replaceAll(RegExp(r'\+$'), '');
    final parts = trimmed.split('.');
    if (parts.length != 4) return null;
    var value = 0;
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return null;
      value = (value << 8) | octet;
    }
    return value;
  }

  /// Formats a 32-bit unsigned IPv4 integer back to dotted-quad notation.
  static String formatIpv4(int value) {
    return '${(value >> 24) & 0xFF}.${(value >> 16) & 0xFF}.${(value >> 8) & 0xFF}.${value & 0xFF}';
  }

  /// Extracts the `/24` prefix string (`a.b.c`) for subnet consistency checks.
  static String? subnet24Prefix(String? raw) {
    final parsed = tryParseIpv4(raw);
    if (parsed == null) return null;
    return '${(parsed >> 24) & 0xFF}.${(parsed >> 16) & 0xFF}.${(parsed >> 8) & 0xFF}';
  }

  /// Compares two IPv4 strings numerically; missing/invalid IPs sort last.
  static int compareIpv4(String? a, String? b) {
    final pa = tryParseIpv4(a);
    final pb = tryParseIpv4(b);
    if (pa == null && pb == null) return 0;
    if (pa == null) return 1;
    if (pb == null) return -1;
    return pa.compareTo(pb);
  }

  static String formatVlanName(TopologyProject project, int? vlanId) {
    if (vlanId == null) return 'Unassigned';
    final name = project.knownVlans[vlanId]?.trim();
    if (name == null || name.isEmpty || name.toUpperCase() == 'VLAN $vlanId') {
      return 'VLAN $vlanId';
    }
    return '$name ($vlanId)';
  }

  /// Builds the IP Allocation Plan rows with duplicate IP, missing IP, and
  /// cross-VLAN `/24` subnet mismatch detection.
  static List<IpAllocationRow> buildIpAllocationRows(TopologyProject project) {
    final switchesById = {for (final sw in project.switches) sw.id: sw};
    final endpointsById = {for (final ep in project.endpoints) ep.id: ep};
    final attachments = MulticastFlowTracer.buildEndpointAttachments(
      switchesById: switchesById,
      endpointsById: endpointsById,
      links: project.links,
    );

    final rawRows = <({
      String nodeId,
      bool isSwitch,
      int? portNumber,
      int? vlanId,
      String? ipAddress,
      String deviceName,
      String interfaceLabel,
      String roleCategory,
      String? macAddress,
    })>[];

    for (final sw in project.switches) {
      rawRows.add((
        nodeId: sw.id,
        isSwitch: true,
        portNumber: null,
        vlanId: 1,
        ipAddress: sw.managementIp?.trim().isEmpty == true
            ? null
            : sw.managementIp?.trim(),
        deviceName: sw.userLabel,
        interfaceLabel: 'Mgmt',
        roleCategory: sw.supportsVlans ? 'Managed Switch' : 'Unmanaged Switch',
        macAddress: sw.macAddress,
      ));
    }

    for (final ep in project.endpoints) {
      final firstPort = ep.effectivePorts.first;
      final att = attachments['${ep.id}:${firstPort.portNumber}'];
      int? vlanId;
      if (att != null && att.sw.supportsVlans) {
        vlanId = att.port.nativeVlan;
      } else if (ep.activeTrafficFlows.isNotEmpty) {
        vlanId = ep.activeTrafficFlows.first.defaultVlanId;
      } else {
        vlanId = 1;
      }
      final iface = ep.effectivePorts.length == 1
          ? firstPort.displayName
          : '${firstPort.displayName} (+${ep.effectivePorts.length - 1} NICs)';
      rawRows.add((
        nodeId: ep.id,
        isSwitch: false,
        portNumber: firstPort.portNumber,
        vlanId: vlanId,
        ipAddress:
            ep.ipAddress?.trim().isEmpty == true ? null : ep.ipAddress?.trim(),
        deviceName: ep.userLabel,
        interfaceLabel: iface,
        roleCategory: ep.category.label,
        macAddress: ep.macAddress,
      ));
    }

    // Count IP occurrences for duplicate detection.
    final ipCounts = <String, int>{};
    final vlanPrefixCounts = <int, Map<String, int>>{};
    for (final row in rawRows) {
      final ip = row.ipAddress;
      if (ip != null && ip.isNotEmpty) {
        ipCounts[ip] = (ipCounts[ip] ?? 0) + 1;
        final prefix = subnet24Prefix(ip);
        if (prefix != null && row.vlanId != null) {
          final map = vlanPrefixCounts.putIfAbsent(row.vlanId!, () => {});
          map[prefix] = (map[prefix] ?? 0) + 1;
        }
      }
    }

    // Determine majority /24 prefix per VLAN.
    final majorityPrefixByVlan = <int, String>{};
    for (final entry in vlanPrefixCounts.entries) {
      if (entry.value.length <= 1) continue;
      final sorted = entry.value.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      majorityPrefixByVlan[entry.key] = sorted.first.key;
    }

    final result = <IpAllocationRow>[];
    for (final row in rawRows) {
      final ip = row.ipAddress;
      IpAllocationStatus status = IpAllocationStatus.ok;
      String detail = 'Valid';

      if (ip == null || ip.isEmpty) {
        status = IpAllocationStatus.missingIp;
        detail = 'No IPv4 assigned';
      } else if ((ipCounts[ip] ?? 0) > 1) {
        status = IpAllocationStatus.duplicateIp;
        detail = 'IP $ip is duplicated across ${ipCounts[ip]} devices';
      } else {
        final prefix = subnet24Prefix(ip);
        final expectedPrefix =
            row.vlanId != null ? majorityPrefixByVlan[row.vlanId!] : null;
        if (prefix == null) {
          status = IpAllocationStatus.subnetMismatch;
          detail = 'Invalid IPv4 format';
        } else if (expectedPrefix != null && prefix != expectedPrefix) {
          status = IpAllocationStatus.subnetMismatch;
          detail =
              'Subnet $prefix.0/24 differs from VLAN ${row.vlanId} majority ($expectedPrefix.0/24)';
        }
      }

      result.add(
        IpAllocationRow(
          nodeId: row.nodeId,
          isSwitch: row.isSwitch,
          portNumber: row.portNumber,
          vlanId: row.vlanId,
          vlanLabel: formatVlanName(project, row.vlanId),
          ipAddress: ip,
          deviceName: row.deviceName,
          interfaceLabel: row.interfaceLabel,
          roleCategory: row.roleCategory,
          macAddress: row.macAddress,
          status: status,
          statusDetail: detail,
        ),
      );
    }

    result.sort((a, b) {
      final vCmp = (a.vlanId ?? 9999).compareTo(b.vlanId ?? 9999);
      if (vCmp != 0) return vCmp;
      final ipCmp = compareIpv4(a.ipAddress, b.ipAddress);
      if (ipCmp != 0) return ipCmp;
      return a.deviceName.compareTo(b.deviceName);
    });
    return result;
  }

  /// Sequentially assigns unused IPv4 addresses starting from [baseIpSpec]
  /// (e.g. `10.101.20.50` or `10.101.20.50+`) to unassigned endpoints on [vlanId].
  static Map<String, String> computeAutoAssignedIps({
    required TopologyProject project,
    required int vlanId,
    required String baseIpSpec,
  }) {
    final startInt = tryParseIpv4(baseIpSpec);
    if (startInt == null) return const {};

    final usedInts = <int>{};
    for (final sw in project.switches) {
      final p = tryParseIpv4(sw.managementIp);
      if (p != null) usedInts.add(p);
    }
    for (final ep in project.endpoints) {
      final p = tryParseIpv4(ep.ipAddress);
      if (p != null) usedInts.add(p);
    }

    final rows = buildIpAllocationRows(project);
    final unassignedEndpoints = rows
        .where(
          (r) =>
              !r.isSwitch &&
              r.vlanId == vlanId &&
              (r.ipAddress == null || r.ipAddress!.trim().isEmpty),
        )
        .toList();

    final basePrefix = startInt & 0xFFFFFF00;
    var host = startInt & 0xFF;
    if (host < 1) host = 1;

    final assignments = <String, String>{};
    for (final row in unassignedEndpoints) {
      while (host <= 254 && usedInts.contains(basePrefix | host)) {
        host++;
      }
      if (host > 254) break;
      final candidate = basePrefix | host;
      usedInts.add(candidate);
      assignments[row.nodeId] = formatIpv4(candidate);
      host++;
    }
    return assignments;
  }

  /// Builds Switch Port Patch Sheet rows across all switches (or a single switch).
  static List<SwitchPortPatchRow> buildSwitchPortPatchRows(
    TopologyProject project, {
    String? switchIdFilter,
    bool hideUnused = false,
  }) {
    final switchesById = {for (final sw in project.switches) sw.id: sw};
    final endpointsById = {for (final ep in project.endpoints) ep.id: ep};

    final rows = <SwitchPortPatchRow>[];
    for (final sw in project.switches) {
      if (switchIdFilter != null && sw.id != switchIdFilter) continue;
      for (final port in sw.ports) {
        NetworkLinkEdge? link;
        for (final l in project.links) {
          if (l.connectsEndpointPort(sw.id, port.portNumber)) {
            link = l;
            break;
          }
        }
        if (hideUnused && link == null) continue;

        String connectedTo = '—';
        double poeLoad = 0.0;
        String stpLabel = sw.isStpActive ? 'FWD' : 'NO STP';
        bool isBlocking = false;

        if (link != null) {
          final isSource = link.sourceNodeId == sw.id &&
              link.sourcePortNumber == port.portNumber;
          final remoteNodeId = isSource ? link.targetNodeId : link.sourceNodeId;
          final remotePort =
              isSource ? link.targetPortNumber : link.sourcePortNumber;

          final remoteSw = switchesById[remoteNodeId];
          final remoteEp = endpointsById[remoteNodeId];
          if (remoteSw != null) {
            connectedTo = '${remoteSw.userLabel} (P$remotePort)';
            if (link.stpState == LinkStpState.blocking &&
                link.blockedAtNodeId == sw.id &&
                link.blockedAtPortNumber == port.portNumber) {
              stpLabel = 'BLK';
              isBlocking = true;
            } else if (link.stpState == LinkStpState.loopUnprotected) {
              stpLabel = 'LOOP!';
              isBlocking = true;
            }
          } else if (remoteEp != null) {
            final epPort = remoteEp.tryPortByNumber(remotePort);
            connectedTo =
                '${remoteEp.userLabel} (${epPort?.displayName ?? 'NIC $remotePort'})';
            if (port.poeEnabled && epPort != null) {
              poeLoad = epPort.effectivePoeDrawWatts;
            }
          }
        } else {
          stpLabel = 'DOWN';
        }

        final vlanSummary = !sw.supportsVlans
            ? 'Unmanaged (All)'
            : (port.portMode == SwitchPortMode.access
                ? formatVlanName(project, port.nativeVlan)
                : 'Native ${port.nativeVlan} | ${(port.allowedVlans.toList()..sort()).join(',')}');

        rows.add(
          SwitchPortPatchRow(
            switchId: sw.id,
            switchName: sw.userLabel,
            portNumber: port.portNumber,
            portLabel: port.customLabel ?? '',
            mediaLabel: port.mediaSpeedLabel,
            mode: port.portMode,
            vlanSummary: vlanSummary,
            poeLoadWatts: poeLoad,
            stpStateLabel: stpLabel,
            connectedTo: connectedTo,
            isConnected: link != null,
            isBlocking: isBlocking,
          ),
        );
      }
    }
    return rows;
  }

  /// Builds Cable Run Schedule rows for every physical link in [project].
  static List<CableScheduleRow> buildCableScheduleRows(TopologyProject project) {
    final switchesById = {for (final sw in project.switches) sw.id: sw};
    final endpointsById = {for (final ep in project.endpoints) ep.id: ep};

    String nodePortLabel(String nodeId, int portNum) {
      final sw = switchesById[nodeId];
      if (sw != null) return '${sw.userLabel} / P$portNum';
      final ep = endpointsById[nodeId];
      if (ep != null) {
        final p = ep.tryPortByNumber(portNum);
        return '${ep.userLabel} / ${p?.displayName ?? 'NIC $portNum'}';
      }
      return '$nodeId / P$portNum';
    }

    PortMediaType? nodePortMedia(String nodeId, int portNum) {
      final sw = switchesById[nodeId];
      if (sw != null) return sw.portByNumber(portNum)?.mediaType;
      final ep = endpointsById[nodeId];
      if (ep != null) return ep.tryPortByNumber(portNum)?.mediaType;
      return null;
    }

    final rows = <CableScheduleRow>[];
    for (var i = 0; i < project.links.length; i++) {
      final link = project.links[i];
      final cableId = 'CBL-${(i + 1).toString().padLeft(2, '0')}';
      final mediaA = nodePortMedia(link.sourceNodeId, link.sourcePortNumber);
      final mediaB = nodePortMedia(link.targetNodeId, link.targetPortNumber);

      String mediaLabel;
      if (link.hasMediaMismatch) {
        mediaLabel = 'MEDIA MISMATCH';
      } else if (mediaA == PortMediaType.sfpFibre ||
          mediaB == PortMediaType.sfpFibre) {
        mediaLabel = link.negotiatedSpeed == PortSpeed.speed10G
            ? 'SFP+ Fiber'
            : 'SFP Fiber';
      } else {
        mediaLabel = 'Cat6A RJ45';
      }

      // Compute PoE label for endpoint links.
      var poeWatts = 0.0;
      final swA = switchesById[link.sourceNodeId];
      final swB = switchesById[link.targetNodeId];
      final epA = endpointsById[link.sourceNodeId];
      final epB = endpointsById[link.targetNodeId];
      if (swA != null && epB != null) {
        final swPort = swA.portByNumber(link.sourcePortNumber);
        final epPort = epB.tryPortByNumber(link.targetPortNumber);
        if ((swPort?.poeEnabled ?? false) && epPort != null) {
          poeWatts = epPort.effectivePoeDrawWatts;
        }
      } else if (swB != null && epA != null) {
        final swPort = swB.portByNumber(link.targetPortNumber);
        final epPort = epA.tryPortByNumber(link.sourcePortNumber);
        if ((swPort?.poeEnabled ?? false) && epPort != null) {
          poeWatts = epPort.effectivePoeDrawWatts;
        }
      }

      final sortedVlans = link.activeVlans.toList()..sort();
      final vlanSummary = link.isValidTrunk
          ? 'Trunk (${sortedVlans.join(', ')})'
          : (sortedVlans.isEmpty
              ? '—'
              : sortedVlans.length == 1
                  ? formatVlanName(project, sortedVlans.first)
                  : 'VLANs ${sortedVlans.join(', ')}');

      String statusLabel = 'OK';
      bool isWarning = false;
      bool isError = false;
      if (link.hasMediaMismatch) {
        statusLabel = 'MISMATCH';
        isError = true;
      } else if (link.stpState == LinkStpState.loopUnprotected) {
        statusLabel = 'LOOP';
        isError = true;
      } else if (link.hasVlanMismatch) {
        statusLabel = 'VLAN MISMATCH';
        isError = true;
      } else if (link.stpState == LinkStpState.blocking) {
        statusLabel = 'STP BLK';
        isWarning = true;
      } else if (link.hasSpeedStepDown) {
        statusLabel = 'STEP-DOWN';
        isWarning = true;
      }

      rows.add(
        CableScheduleRow(
          cableId: cableId,
          linkId: link.id,
          fromDevicePort: nodePortLabel(link.sourceNodeId, link.sourcePortNumber),
          toDevicePort: nodePortLabel(link.targetNodeId, link.targetPortNumber),
          mediaTypeLabel: mediaLabel,
          negotiatedSpeedLabel: link.negotiatedSpeed.label,
          vlanTrunkSummary: vlanSummary,
          poeLabel: poeWatts > 0 ? '${poeWatts.toStringAsFixed(1)}W' : '—',
          statusLabel: statusLabel,
          isWarning: isWarning,
          isError: isError,
        ),
      );
    }
    return rows;
  }
}
