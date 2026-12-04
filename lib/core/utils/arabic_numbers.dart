/// Utility for formatting numbers and percentages into Eastern Arabic numerals
/// (الأرقام العربية الشرقية: ٠ ١ ٢ ٣ ٤ ٥ ٦ ٧ ٨ ٩) when the app is in Arabic mode.
library;

const List<String> _western = [
  '0',
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '%',
];

const List<String> _easternArabic = [
  '٠',
  '١',
  '٢',
  '٣',
  '٤',
  '٥',
  '٦',
  '٧',
  '٨',
  '٩',
  '٪',
];

/// Replaces Western digits 0-9 and '%' with Eastern Arabic numerals if [isAr] is true.
String toArabicDigits(dynamic value, [bool isAr = true]) {
  if (value == null) return '';
  final str = value.toString();
  if (!isAr) return str;
  var res = str;
  for (int i = 0; i < _western.length; i++) {
    res = res.replaceAll(_western[i], _easternArabic[i]);
  }
  return res;
}

extension ArabicNumberFormatString on String {
  String toArabicDigits([bool isAr = true]) {
    if (!isAr) return this;
    var res = this;
    for (int i = 0; i < _western.length; i++) {
      res = res.replaceAll(_western[i], _easternArabic[i]);
    }
    return res;
  }
}

extension ArabicNumberFormatNum on num {
  String toArabicDigits([bool isAr = true]) {
    final str = toString();
    if (!isAr) return str;
    return str.toArabicDigits(true);
  }
}
