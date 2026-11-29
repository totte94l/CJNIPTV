import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Flutter collects Dart package notices; native libraries need explicit notices.
void registerNativeLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'libmpv / FFmpeg native playback libraries',
    ], await rootBundle.loadString('assets/licenses/native.txt'));
    yield LicenseEntryWithLineBreaks([
      'Lato typeface',
    ], await rootBundle.loadString('assets/licenses/Lato-OFL.txt'));
  });
}
