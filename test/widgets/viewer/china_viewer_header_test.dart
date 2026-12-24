import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/widgets/viewer/overlay/top/china_viewer_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../common.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    await setUpAllServices();
  });
  tearDownAll(tearDownAllServices);

  testWidgets('China viewer header keeps only the capture time and place slot', (tester) async {
    final entry = AvesEntry(
      id: 1,
      uri: 'content://media/1',
      path: null,
      contentId: null,
      pageId: null,
      sourceMimeType: 'image/jpeg',
      width: 4000,
      height: 3000,
      sourceRotationDegrees: 0,
      sizeBytes: 1024,
      sourceTitle: 'IMG_TEST.jpg',
      dateAddedSecs: null,
      dateModifiedMillis: null,
      sourceDateTakenMillis: DateTime(2020, 1, 2, 3, 4).millisecondsSinceEpoch,
      durationMillis: null,
      trashed: false,
      origin: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChinaViewerHeader(entry: entry)),
      ),
    );

    expect(find.byType(IconButton), findsNothing);
    expect(find.textContaining('IMG_TEST'), findsNothing);
    expect(find.textContaining('4000'), findsNothing);
    expect(find.textContaining('1/'), findsNothing);

    Text dateText() => tester.widgetList<Text>(find.descendant(of: find.byType(ChinaViewerHeader), matching: find.byType(Text))).first;

    expect(dateText().data, isNot(contains('2020')));
    expect(dateText().data, contains('·'));
    expect(dateText().style?.fontSize, 14);
    expect(dateText().style?.color, Theme.of(tester.element(find.byType(ChinaViewerHeader))).colorScheme.onSurface);

    entry.addressDetails = const AddressDetails(id: 1, locality: '杭州');
    await tester.pump();
    expect(find.text('杭州'), findsOneWidget);
    expect(tester.getTopLeft(find.text('杭州')).dy, greaterThan(tester.getTopLeft(find.textContaining('·')).dy));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: ChinaViewerHeader(entry: entry)),
      ),
    );
    expect(dateText().style?.color, Theme.of(tester.element(find.byType(ChinaViewerHeader))).colorScheme.onSurface);
  });
}
