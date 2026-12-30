import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';

import 'cli/design_scout_cli_runner.dart';
import 'data/services/suite_theme_service.dart';
import 'ui/features/sandbox_screen.dart';
import 'ui/features/sandbox_view_model.dart';
import 'ui/theme/app_theme.dart';

String? _readArgValue(List<String> args, String flag) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == flag && i + 1 < args.length) {
      return args[i + 1].trim();
    }
    if (arg.startsWith('$flag=')) {
      return arg.substring(flag.length + 1).trim();
    }
  }
  return null;
}

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();

  final dataDir = _readArgValue(args, '--data-dir');
  if (dataDir != null && dataDir.isNotEmpty) {
    SuitePaths.setDataDirOverride(dataDir);
  }

  final controlPortStr = _readArgValue(args, '--control-port');
  final controlPort =
      controlPortStr != null ? int.tryParse(controlPortStr) : null;
  final controlHost = _readArgValue(args, '--control-host') ?? '127.0.0.1';
  final controlToken =
      _readArgValue(args, '--control-token') ??
      Platform.environment['SCOUT_CONTROL_TOKEN'];

  try {
    await SharedDeviceDatabase.instance.init();
  } catch (e) {
    debugPrint('Shared database initialization notice: $e');
  }

  final themeService = SuiteThemeService();
  final initialMode = await themeService.initAndReadTheme();
  AppTheme.isDark = initialMode != 'light';

  runApp(
    DesignScoutApp(
      themeService: themeService,
      controlPort: controlPort,
      controlHost: controlHost,
      controlToken: controlToken,
    ),
  );
}

class DesignScoutApp extends StatefulWidget {
  const DesignScoutApp({
    super.key,
    this.themeService,
    this.showStartupAdvisory = true,
    this.controlPort,
    this.controlHost = '127.0.0.1',
    this.controlToken,
  });

  final SuiteThemeService? themeService;
  final bool showStartupAdvisory;
  final int? controlPort;
  final String controlHost;
  final String? controlToken;

  @override
  State<DesignScoutApp> createState() => _DesignScoutAppState();
}

class _DesignScoutAppState extends State<DesignScoutApp>
    with WidgetsBindingObserver {
  late final SuiteThemeService _themeService;
  late final SandboxViewModel _viewModel;
  StreamSubscription<String>? _themeSub;
  SuiteControlServer? _controlServer;
  String _themeMode = AppTheme.isDark ? 'dark' : 'light';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _themeService = widget.themeService ?? SuiteThemeService();
    _viewModel = SandboxViewModel(themeService: _themeService);
    unawaited(_viewModel.init());

    _themeSub = _themeService.onThemeModeChanged.listen((mode) {
      if (mounted && mode != _themeMode) {
        setState(() {
          _themeMode = mode;
          AppTheme.isDark = (mode == 'dark');
        });
        _viewModel.notifyThemeChanged();
      }
    });

    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_startControlServer());
    }
  }

  Future<void> _startControlServer() async {
    final server = SuiteControlServer(
      appId: 'design-scout',
      version: designScoutVersion,
      port: widget.controlPort ?? SuiteControlPorts.designScout,
      host: widget.controlHost,
      mode: 'gui',
      authToken: widget.controlToken,
      runtimeRegistry: SuiteRuntimeRegistry(),
      onStatus: () {
        final project = _viewModel.project;
        final validation = _viewModel.validation;
        return {
          'projectName': project.name,
          'switchCount': project.switches.length,
          'endpointCount': project.endpoints.length,
          'linkCount': project.links.length,
          'valid': validation.criticalCount == 0,
          'errorCount': validation.criticalCount,
          'warningCount': validation.warningCount,
          'infoCount': validation.infoCount,
          'themeMode': _themeMode,
        };
      },
      onCapabilities: () => {
        'appId': 'design-scout',
        'appName': 'Design Scout',
        'version': designScoutVersion,
        'mode': 'gui',
        'defaultControlPort': SuiteControlPorts.designScout,
        'actions': const ['load-project', 'load-scenario'],
      },
      onResults: () => buildValidationSummaryPayload(
        _viewModel.project,
        _viewModel.validation,
      ),
      onAction: (actionName, params) async {
        switch (actionName) {
          case 'load-project':
            final path = (params['path'] as String?)?.trim() ?? '';
            if (path.isEmpty) {
              throw ArgumentError('Missing required "path" parameter.');
            }
            await _viewModel.loadProjectFromFile(path);
            return buildValidationSummaryPayload(
              _viewModel.project,
              _viewModel.validation,
            );
          case 'load-scenario':
            final scenario = (params['scenario'] as String?)?.trim() ?? '';
            switch (scenario) {
              case 'healthy':
                _viewModel.loadDemoHealthyRing();
              case 'broken':
                _viewModel.loadDemoBrokenRing();
              case 'loop':
                _viewModel.loadDemoUnmanagedLoop();
              default:
                throw ArgumentError(
                  'Unknown scenario "$scenario". Expected: healthy, broken, loop.',
                );
            }
            return buildValidationSummaryPayload(
              _viewModel.project,
              _viewModel.validation,
            );
          default:
            throw ArgumentError('Unknown action: $actionName');
        }
      },
      onShutdown: () async {
        await _teardownRuntime();
        exit(0);
      },
    );

    try {
      await server.start();
      _controlServer = server;
    } catch (e) {
      debugPrint('SuiteControlServer startup warning: $e');
    }
  }

  Future<void> _teardownRuntime() async {
    try {
      await _controlServer?.stop();
      _controlServer = null;
    } catch (_) {}
    _themeService.dispose();
    if (SharedDeviceDatabase.instance.isInitialized) {
      try {
        SharedDeviceDatabase.instance.close();
      } catch (_) {}
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await _teardownRuntime();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _themeSub?.cancel();
    unawaited(_controlServer?.stop());
    _themeService.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<SandboxViewModel>.value(
      value: _viewModel,
      child: MaterialApp(
        title: 'Design Scout - Network Topology & Protocol Sandbox',
        debugShowCheckedModeBanner: false,
        themeMode: AppTheme.isDark ? ThemeMode.dark : ThemeMode.light,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        home: SandboxScreen(showStartupAdvisory: widget.showStartupAdvisory),
      ),
    );
  }
}
