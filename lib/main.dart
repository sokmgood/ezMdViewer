import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'workspace.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  final preferences = SharedPreferencesAsync();
  final dark = await preferences.getBool('darkTheme') ?? true;
  final buildVersion = (await PackageInfo.fromPlatform()).version;
  final version = buildVersion.endsWith('.0')
      ? buildVersion.substring(0, buildVersion.length - 2)
      : buildVersion;
  windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(1250, 820),
      minimumSize: Size(870, 560),
      center: true,
      title: 'hangsang md viewer',
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );
  await windowManager.setPreventClose(true);
  runApp(
    ViewerApp(
      initialPath: arguments.where(isMarkdownPath).firstOrNull,
      version: version,
      preferences: preferences,
      dark: dark,
    ),
  );
}

class ViewerApp extends StatefulWidget {
  const ViewerApp({
    super.key,
    required this.initialPath,
    required this.version,
    required this.preferences,
    required this.dark,
  });

  final String? initialPath;
  final String version;
  final SharedPreferencesAsync preferences;
  final bool dark;

  @override
  State<ViewerApp> createState() => _ViewerAppState();
}

class _ViewerAppState extends State<ViewerApp> {
  late bool dark = widget.dark;

  @override
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff797be0),
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: dark ? const Color(0xffdce1ff) : const Color(0xff4944a3),
          onPrimary: dark ? const Color(0xff20254b) : Colors.white,
          surface: dark ? const Color(0xff191d3e) : const Color(0xfffdfdff),
          surfaceContainer: dark
              ? const Color(0xff23274b)
              : const Color(0xfff1f0fc),
          outlineVariant: dark
              ? const Color(0xff383e66)
              : const Color(0xffdedff0),
        );
    return MaterialApp(
      title: 'hangsang md viewer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: dark
            ? const Color(0xff10142e)
            : const Color(0xffeaeaf7),
        fontFamily: Platform.isMacOS ? 'Helvetica Neue' : 'Segoe UI',
        tooltipTheme: const TooltipThemeData(
          waitDuration: Duration(milliseconds: 350),
        ),
      ),
      localizationsDelegates: Workspace.localizationsDelegates,
      home: Workspace(
        version: widget.version,
        initialPath: widget.initialPath,
        dark: dark,
        onThemeChanged: (value) {
          setState(() => dark = value);
          widget.preferences.setBool('darkTheme', value);
        },
      ),
    );
  }
}
