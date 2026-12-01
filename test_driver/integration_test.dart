import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// يحفظ كل لقطة كملف PNG في build/screenshots/raw
Future<void> main() => integrationDriver(
      onScreenshot: (name, bytes, [args]) async {
        final f = File('build/screenshots/raw/$name.png');
        await f.parent.create(recursive: true);
        await f.writeAsBytes(bytes);
        return true;
      },
    );
