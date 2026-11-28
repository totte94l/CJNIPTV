import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:cjn_iptv/core/storage.dart';

/// Run in two separate app processes using tool/run_secure_storage_check.py.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'a synthetic credential survives process restart and is deleted',
    (tester) async {
      const phase = String.fromEnvironment('VAULT_PHASE');
      const run = String.fromEnvironment('VAULT_RUN');
      expect(run, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(phase, anyOf('write', 'verify'));
      const vault = Vault();
      const value = 'SYNTHETIC_RESTART_CREDENTIAL';
      final key = 'cjn-native-restart:$run';
      if (phase == 'write') {
        await vault.write(key, value).timeout(const Duration(seconds: 15));
        expect(
          await vault.read(key).timeout(const Duration(seconds: 15)),
          value,
        );
        return; // Keep only this unique synthetic key for the second process.
      }
      try {
        expect(
          await vault.read(key).timeout(const Duration(seconds: 15)),
          value,
        );
      } finally {
        await vault.delete(key).timeout(const Duration(seconds: 15));
      }
      expect(
        await vault.read(key).timeout(const Duration(seconds: 15)),
        isNull,
      );
    },
  );
}
