import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Opt-in local CI evidence from the exact packaged app, without a driver.
/// Release builds disable it unless explicitly compiled with CJN_PACKAGE_PROBE.
/// Normal launches capture nothing; token and demo-only guards still apply.
class StartupProbe {
  static String? get _token {
    const diagnosticBuild = bool.fromEnvironment('CJN_PACKAGE_PROBE');
    if ((!kDebugMode && !diagnosticBuild) ||
        !(Platform.isMacOS || Platform.isWindows))
      return null;
    final value = Platform.environment['CJN_STARTUP_SMOKE'];
    return value != null && RegExp(r'^[a-f0-9]{32}$').hasMatch(value)
        ? value
        : null;
  }

  static bool get enabled => _token != null;

  static void failed() {
    final token = _token;
    if (token == null) return;
    final report = {'token': token, 'status': 'failed'};
    try {
      File(
        '${Directory.systemTemp.path}/cjn-startup-$token.json',
      ).writeAsStringSync(jsonEncode(report), flush: true);
    } catch (_) {}
    Zone.root.print('CJN_STARTUP_SMOKE ${jsonEncode(report)}');
  }

  static Future<void> capture(
    GlobalKey boundary, {
    required bool demo,
    required int channels,
    required double volume,
  }) async {
    final token = _token;
    if (token == null) return;
    // Never capture an actual account or its viewing data, even if invoked by
    // a developer against an existing installation instead of the CI profile.
    if (!demo) throw StateError('Startup capture requires demo mode.');
    await WidgetsBinding.instance.endOfFrame;
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final frame = await render.toImage(pixelRatio: 1);
    try {
      final raw = (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final rgba = raw.buffer.asUint8List();
      final colors = <int>{};
      var nonBlack = 0, samples = 0;
      for (var i = 0; i + 3 < rgba.length; i += 256) {
        samples++;
        if (rgba[i] + rgba[i + 1] + rgba[i + 2] > 24) nonBlack++;
        if (colors.length < 64) {
          colors.add((rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]);
        }
      }
      final png = (await frame.toByteData(format: ui.ImageByteFormat.png))!;
      final path = '${Directory.systemTemp.path}/cjn-startup-$token.png';
      await File(path).writeAsBytes(png.buffer.asUint8List(), flush: true);
      final report = {
        'token': token,
        'status': 'ready',
        'image': path,
        'channels': channels,
        'volume': volume,
        'width': frame.width,
        'height': frame.height,
        'colors': colors.length,
        'nonBlackRatio': samples == 0 ? 0 : nonBlack / samples,
      };
      await File(
        '${Directory.systemTemp.path}/cjn-startup-$token.json',
      ).writeAsString(jsonEncode(report), flush: true);
      // This deliberately emits only the opted-in, whitelisted test report.
      Zone.root.print('CJN_STARTUP_SMOKE ${jsonEncode(report)}');
    } finally {
      frame.dispose();
    }
  }
}
