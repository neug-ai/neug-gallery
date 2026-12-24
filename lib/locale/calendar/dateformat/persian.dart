// ignore_for_file: non_constant_identifier_names
import 'package:aves/locale/calendar/dateformat/base.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart' hide DateFormatter;

class PersianDateFormatDelegate extends DateFormatDelegate {
  final bool forceWesternArabicNumerals;

  const new({
    required super.languageTag,
    required this.forceWesternArabicNumerals,
  });

  String _format(DateTime date, String Function(JalaliFormatter formatter) format) {
    final value = format(Jalali.fromDateTime(date).formatter);
    return forceWesternArabicNumerals ? value : _localizeDigits(value);
  }

  String _localizeDigits(String value) {
    if (!languageTag.toLowerCase().startsWith('fa')) return value;
    const western = '0123456789';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    return value.split('').map((char) {
      final index = western.indexOf(char);
      return index == -1 ? char : persian[index];
    }).join();
  }

  @override
  DateFormatter get y =>
      (date) => _format(date, (f) => f.y);

  @override
  DateFormatter get MMM =>
      (date) => _format(date, (f) => f.mN);

  @override
  DateFormatter get MMMM => MMM;

  @override
  DateFormatter get d =>
      (date) => _format(date, (f) => f.d);

  @override
  DateFormatter get MMMd =>
      (date) => _format(date, (f) => '${f.d} ${f.mN}');

  @override
  DateFormatter get MMMMd => MMMd;

  @override
  DateFormatter get yMMM =>
      (date) => _format(date, (f) => '${f.mN} ${f.y}');

  @override
  DateFormatter get yMMMM => yMMM;

  @override
  DateFormatter get MMMEd =>
      (date) => _format(date, (f) => '${f.wN}، ${f.d} ${f.mN}');

  @override
  DateFormatter get yMd =>
      (date) => _format(date, (f) => '${f.y}/${f.mm}/${f.dd}');

  @override
  DateFormatter get yMMMd =>
      (date) => _format(date, (f) => '${f.d} ${f.mN} ${f.y}');

  @override
  DateFormatter get yMMMMd => yMMMd;

  @override
  DateFormatter get yMMMMEEEEd =>
      (date) => _format(date, (f) => '${f.wN}، ${f.d} ${f.mN} ${f.y}');

  @override
  DateFormatter get Hm => DateFormat.Hm(languageTag).format;

  @override
  DateFormatter get jm => DateFormat.jm(languageTag).format;
}
