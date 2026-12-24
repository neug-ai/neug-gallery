import 'dart:io';

import 'package:aves/app_flavor.dart';
import 'package:aves/main_common.dart';
import 'package:aves/widget_common.dart';
import 'package:aves/widgets/ios/photo_library_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

const AppFlavor _flavor = .china;

@pragma('vm:entry-point')
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['NeuG Gallery'], await rootBundle.loadString('assets/THIRD_PARTY_NOTICES.txt'));
    for (final model in ['YuNet', 'SFace']) {
      yield LicenseEntryWithLineBreaks([model], await rootBundle.loadString('android/app/src/china/assets/face_models/LICENSE-$model.txt'));
    }
  });
  await LiquidGlassWidgets.initialize();
  if (Platform.isIOS) {
    runApp(const IosAvesApp());
    return;
  }
  mainCommon(_flavor);
}

@pragma('vm:entry-point')
void widgetMain() => widgetMainCommon(_flavor);
