import 'dart:io';

import 'package:design_scout/cli/design_scout_cli_runner.dart';

Future<void> main(List<String> args) async {
  final runner = DesignScoutCliRunner();
  runner.installSignalHandlers();
  try {
    exitCode = await runner.run(args);
  } finally {
    await runner.disposeSignalHandlers();
  }
}
