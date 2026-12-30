import 'package:material_ui/material_ui.dart';

import '../../domain/models/enums.dart';

/// UI icon extension for [EndpointCategory], kept in the UI layer so
/// `lib/domain/models/enums.dart` remains pure Dart for `design_scout_cli`.
extension EndpointCategoryUi on EndpointCategory {
  IconData get icon => switch (this) {
        EndpointCategory.console => Icons.tune,
        EndpointCategory.gatewayNode => Icons.settings_input_hdmi,
        EndpointCategory.audioDsp => Icons.graphic_eq,
        EndpointCategory.mediaServer => Icons.dns,
        EndpointCategory.controlPc => Icons.computer,
        EndpointCategory.genericEndpoint => Icons.devices_other,
      };
}
