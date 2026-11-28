import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models.dart';

abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class Vault implements SecretStore {
  const Vault();
  // This app does not share secrets with other apps. The documented macOS
  // non-sharing Keychain mode avoids a provisioning-only entitlement while
  // retaining OS Keychain storage and access control on development builds.
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(
      usesDataProtectionKeychain: false,
      accountName: 'dev.cjn.live.credentials',
    ),
  );
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

// One serialized writer, atomic replacement, and a recoverable previous version.
class LocalStore {
  LocalStore(this.file);
  final File file;
  Map<String, dynamic> data = {'schema': 2};
  Future<void> _pending = Future.value();
  String? warning;
  Future<void> load() async {
    for (final candidate in [file, File('${file.path}.bak')]) {
      if (!await candidate.exists()) continue;
      try {
        final value = await decodeState(await candidate.readAsString());
        final version = value['schema'] as int? ?? 0;
        if (version > 2)
          throw const AppFailure('This data needs a newer app version.');
        // v2 adds optional, account-scoped channel lists; older keys are intact.
        if (version < 2) value['schema'] = 2;
        data = value;
        if (candidate.path != file.path)
          warning = 'Recovered the previous saved state.';
        return;
      } on AppFailure {
        rethrow;
      } catch (_) {
        warning = 'Saved state could not be read. A backup was attempted.';
      }
    }
  }

  Future<void> save() {
    final state = Map<String, dynamic>.from(data);
    final operation = _pending.then((_) async {
      final snapshot = await encodeState(state);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.new');
      await temp.writeAsString(snapshot, flush: true);
      if (await file.exists()) {
        final backup = File('${file.path}.bak');
        if (await backup.exists()) await backup.delete();
        await file.rename(backup.path);
      }
      await temp.rename(file.path);
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  Set<String> get favorites =>
      Set<String>.from(data['favorites'] as List? ?? []);
  Future<void> favorite(String id) async {
    final f = favorites;
    if (!f.remove(id)) f.add(id);
    data['favorites'] = f.toList();
    await save();
  }
}

Future<Map<String, dynamic>> decodeState(String text) =>
    Isolate.run(() => jsonDecode(text) as Map<String, dynamic>);
Future<String> encodeState(Map<String, dynamic> state) =>
    Isolate.run(() => jsonEncode(state));
