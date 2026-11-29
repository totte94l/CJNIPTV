import 'dart:io';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 2),
  responseDataCallback: (data) async {
    if (data?['phase'] != Platform.environment['CJN_VAULT_PHASE']) {
      throw StateError(
        'The restarted app did not execute the expected vault phase.',
      );
    }
  },
);
