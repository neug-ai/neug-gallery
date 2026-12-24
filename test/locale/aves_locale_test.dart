import 'package:aves/locale/aves_locale.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  test('Gregorian locale formats dates and decimal numbers with intl', () {
    final locale = AvesLocale(
      languageTag: 'en',
      calendar: ACalendar.gregorian,
      forceWesternArabicNumerals: true,
    );

    expect(locale.yMd(DateTime(2026, 9, 10)), '9/10/2026');
    expect(locale.decimalNumberFormat().format(1234), '1,234');
  });

  test('Persian calendar formatting remains available without ICU4X', () {
    final locale = AvesLocale(
      languageTag: 'fa',
      calendar: ACalendar.persian,
      forceWesternArabicNumerals: true,
    );

    expect(locale.yMd(DateTime(2026, 3, 21)), '1405/01/01');
  });
}
