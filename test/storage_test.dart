import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:cjn_iptv/core/storage.dart';

void main() {
  test(
    'existing v1 settings migrate and unknown future schemas are preserved',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-migrate-');
      try {
        final file = File('${dir.path}/state.json');
        await file.writeAsString(
          '{"schema":1,"favorites":["account:1"],"mappings":{"account:1":"source|station"}}',
        );
        final store = LocalStore(file);
        await store.load();
        expect(store.data['schema'], 2);
        expect(store.favorites, {'account:1'});
        expect(store.data['mappings'], {'account:1': 'source|station'});
        const future = '{"schema":99,"favorites":["future:1"]}';
        await file.writeAsString(future);
        await expectLater(LocalStore(file).load(), throwsA(anything));
        expect(await file.readAsString(), future);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'favorites and mappings survive restart and v0 migrates without data loss',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-store-');
      try {
        final file = File('${dir.path}/state.json');
        await file.writeAsString(
          '{"favorites":["a:1"],"mappings":{"a:1":"s|x"}}',
        );
        final store = LocalStore(file);
        await store.load();
        expect(store.data['schema'], 2);
        await Future.wait([store.favorite('b:2'), store.favorite('a:3')]);
        final restored = LocalStore(file);
        await restored.load();
        expect(restored.favorites, {'a:1', 'b:2', 'a:3'});
        expect(restored.data['mappings'], {'a:1': 's|x'});
        await file.writeAsString('broken');
        final recovered = LocalStore(file);
        await recovered.load();
        expect(recovered.favorites, contains('a:1'));
        expect(recovered.warning, isNotNull);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
