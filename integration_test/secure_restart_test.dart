import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cjn_iptv/core/storage.dart';

/// Run in two separate app processes using tool/run_secure_storage_check.py.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'a synthetic credential survives process restart and is deleted',
    (tester) async {
      const requestedPhase = String.fromEnvironment(
        'VAULT_PHASE',
        defaultValue: 'auto',
      );
      const run = String.fromEnvironment('VAULT_RUN');
      expect(run, matches(RegExp(r'^[a-f0-9]{32}$')));
      final directory = await getApplicationSupportDirectory();
      final marker = File('${directory.path}/cjn-native-restart-$run');
      final phase = requestedPhase == 'auto'
          ? (await marker.exists() ? 'verify' : 'write')
          : requestedPhase;
      expect(phase, anyOf('write', 'verify'));
      binding.reportData = {'phase': phase};
      const vault = Vault();
      const value = 'SYNTHETIC_RESTART_CREDENTIAL';
      final key = 'cjn-native-restart:$run';
      if (phase == 'write') {
        await vault.write(key, value).timeout(const Duration(seconds: 15));
        expect(
          await vault.read(key).timeout(const Duration(seconds: 15)),
          value,
        );
        await directory.create(recursive: true);
        await marker.writeAsString('$pid', flush: true);
        return; // Keep only this unique synthetic key for the second process.
      }
      try {
        expect(
          await marker.readAsString(),
          isNot('$pid'),
          reason: 'Verification must run in a different process.',
        );
        expect(
          await vault.read(key).timeout(const Duration(seconds: 15)),
          value,
        );
      } finally {
        await vault.delete(key).timeout(const Duration(seconds: 15));
        if (await marker.exists()) await marker.delete();
      }
      expect(
        await vault.read(key).timeout(const Duration(seconds: 15)),
        isNull,
      );
    },
  );
}
