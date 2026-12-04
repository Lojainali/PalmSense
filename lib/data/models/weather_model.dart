import '../../core/utils/arabic_numbers.dart';

class WeatherModel {
  final String cityName;
  final double tempC;
  final int humidity;
  final String conditionText;
  final String conditionIcon;
  final double windKph;

  const WeatherModel({
    required this.cityName,
    required this.tempC,
    required this.humidity,
    required this.conditionText,
    required this.conditionIcon,
    required this.windKph,
  });

  /// Date Palm Fungal Disease Risk Level
  String get riskLevel {
    if (humidity >= 70) return 'High Fungal Risk';
    if (tempC >= 40) return 'Heat Stress Risk';
    if (tempC <= 15) return 'Growth Slowdown';
    return 'Low Fungal Risk';
  }

  /// Recommended action in English based on live weather
  String get actionRecommendationEn {
    if (humidity >= 70) {
      return 'High humidity ($humidity%). High risk of fungal spore spread (Leaf Spots & Black Scorch). Avoid overhead irrigation and apply preventive copper fungicide.';
    } else if (tempC >= 40) {
      return 'Extreme temperature (${tempC.round()}°C). Ensure deep root irrigation during early morning or evening to prevent palm frond desiccation.';
    } else if (tempC <= 15) {
      return 'Cool weather (${tempC.round()}°C). Fungal germination slows down. Reduce watering frequency and inspect frond bases for stagnant moisture.';
    } else {
      return 'Optimal weather conditions (${tempC.round()}°C, $humidity% Humidity). Fungal risk is low. Maintain regular farm monitoring.';
    }
  }

  /// Recommended action in Arabic based on live weather
  String get actionRecommendationAr {
    final hStr = '$humidity'.toArabicDigits(true);
    final tStr = '${tempC.round()}'.toArabicDigits(true);
    if (humidity >= 70) {
      return 'رطوبة عالية ($hStr٪). خطر مرتفع لانتشار الفطريات (تبقعات الأوراق واللفحة السوداء). تجنب الري الرشي وقم برش مبيد نحاسي وقائي.';
    } else if (tempC >= 40) {
      return 'حرارة مرتفعة جداً ($tStr°م). يوصى بالري العميق في الصباح الباكر أو المساء لحماية سعف النخيل من الجفاف.';
    } else if (tempC <= 15) {
      return 'طقس بارد ($tStr°م). تباطؤ انتشار الفطريات. قلل فترات الري وافحص قواعد السعف لتجنب تراكم الرطوبة.';
    } else {
      return 'طقس ممتاز ومناسب ($tStr°م، رطوبة $hStr٪). خطر الفطريات منخفض. حافظ على الفحص الدوري للمزرعة.';
    }
  }
}
