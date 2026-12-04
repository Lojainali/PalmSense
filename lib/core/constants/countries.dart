class AppCountries {
  static const List<String> countriesEn = [
    'Egypt',
    'Saudi Arabia',
    'United Arab Emirates',
    'Iraq',
    'Algeria',
    'Oman',
    'Morocco',
    'Tunisia',
    'Kuwait',
    'Qatar',
    'Bahrain',
    'Jordan',
  ];

  static const List<String> countriesAr = [
    'مصر',
    'المملكة العربية السعودية',
    'الإمارات العربية المتحدة',
    'العراق',
    'الجزائر',
    'سلطنة عمان',
    'المملكة المغربية',
    'الجمهورية التونسية',
    'دولة الكويت',
    'دولة قطر',
    'مملكة البحرين',
    'المملكة الأردنية الهاشمية',
  ];

  /// Major cities and agricultural date-palm cultivation regions per country.
  static const Map<String, List<({String en, String ar})>> citiesByCountry = {
    'Egypt': [
      (en: 'Cairo', ar: 'القاهرة'),
      (en: 'Giza', ar: 'الجيزة'),
      (en: 'Alexandria', ar: 'الإسكندرية'),
      (en: 'New Valley (Kharga)', ar: 'الوادي الجديد (الخارجة)'),
      (en: 'Siwa Oasis', ar: 'واحة سيوة'),
      (en: 'Aswan', ar: 'أسوان'),
      (en: 'Luxor', ar: 'الأقصر'),
      (en: 'Fayoum', ar: 'الفيوم'),
      (en: 'Ismailia', ar: 'الإسماعيلية'),
      (en: 'Sharkia', ar: 'الشرقية'),
      (en: 'Dakahlia', ar: 'الدقهلية'),
      (en: 'Beheira', ar: 'البحيرة'),
      (en: 'Minya', ar: 'المنيا'),
      (en: 'Asyut', ar: 'أسيوط'),
      (en: 'Sohag', ar: 'سوهاج'),
      (en: 'Qena', ar: 'قنا'),
      (en: 'Matrouh', ar: 'مرسى مطروح'),
    ],
    'Saudi Arabia': [
      (en: 'Riyadh', ar: 'الرياض'),
      (en: 'Al-Qassim (Buraidah)', ar: 'القصيم (بريدة)'),
      (en: 'Al-Ahsa', ar: 'الأحساء'),
      (en: 'Medina', ar: 'المدينة المنورة'),
      (en: 'Jeddah', ar: 'جدة'),
      (en: 'Makkah', ar: 'مكة المكرمة'),
      (en: 'Hail', ar: 'حائل'),
      (en: 'Tabuk', ar: 'تبوك'),
      (en: 'Al-Jouf (Sakaka)', ar: 'الجوف (سكاكا)'),
      (en: 'Najran', ar: 'نجران'),
      (en: 'Al-Kharj', ar: 'الخرج'),
      (en: 'Dammam', ar: 'الدمام'),
    ],
    'United Arab Emirates': [
      (en: 'Abu Dhabi', ar: 'أبو ظبي'),
      (en: 'Al Ain', ar: 'العين'),
      (en: 'Dubai', ar: 'دبي'),
      (en: 'Sharjah', ar: 'الشارقة'),
      (en: 'Ras Al Khaimah', ar: 'رأس الخيمة'),
      (en: 'Fujairah', ar: 'الفجيرة'),
      (en: 'Ajman', ar: 'عجمان'),
      (en: 'Umm Al Quwain', ar: 'أم القيوين'),
      (en: 'Liwa Oasis', ar: 'واحة ليوا'),
    ],
    'Iraq': [
      (en: 'Baghdad', ar: 'بغداد'),
      (en: 'Basra', ar: 'البصرة'),
      (en: 'Karbala', ar: 'كربلاء'),
      (en: 'Najaf', ar: 'النجف'),
      (en: 'Babylon (Hillah)', ar: 'بابل (الحلة)'),
      (en: 'Diwaniya', ar: 'الديوانية'),
      (en: 'Dhi Qar (Nasiriyah)', ar: 'ذي قار (الناصرية)'),
      (en: 'Maysan (Amarah)', ar: 'ميسان (العمارة)'),
      (en: 'Diyala', ar: 'ديالى'),
    ],
    'Algeria': [
      (en: 'Biskra (Tolga)', ar: 'بسكرة (طولقة)'),
      (en: 'Ouargla', ar: 'ورقلة'),
      (en: 'El Oued', ar: 'الوادي'),
      (en: 'Ghardaia', ar: 'غرداية'),
      (en: 'Adrar', ar: 'أدرار'),
      (en: 'Algiers', ar: 'الجزائر العاصمة'),
      (en: 'Oran', ar: 'وهران'),
    ],
    'Oman': [
      (en: 'Muscat', ar: 'مسقط'),
      (en: 'Nizwa', ar: 'نزوى'),
      (en: 'Sohar', ar: 'صحار'),
      (en: 'Rustaq', ar: 'الرستاق'),
      (en: 'Ibri', ar: 'عبري'),
      (en: 'Salalah', ar: 'صلالة'),
    ],
    'Morocco': [
      (en: 'Errachidia', ar: 'الرشيدية'),
      (en: 'Zagora', ar: 'زاكورة'),
      (en: 'Ouarzazate', ar: 'ورزازات'),
      (en: 'Figuig', ar: 'فكيك'),
      (en: 'Marrakech', ar: 'مراكش'),
      (en: 'Rabat', ar: 'الرباط'),
      (en: 'Casablanca', ar: 'الدار البيضاء'),
    ],
    'Tunisia': [
      (en: 'Tozeur', ar: 'توزر'),
      (en: 'Kebili', ar: 'قبلي'),
      (en: 'Gabes', ar: 'قابس'),
      (en: 'Gafsa', ar: 'قفصة'),
      (en: 'Tunis', ar: 'تونس العاصمة'),
      (en: 'Sfax', ar: 'صفاقس'),
    ],
    'Kuwait': [
      (en: 'Kuwait City', ar: 'مدينة الكويت'),
      (en: 'Al Wafrah', ar: 'الوفرة'),
      (en: 'Al Abdali', ar: 'العبدلي'),
      (en: 'Jahra', ar: 'الجهراء'),
      (en: 'Ahmadi', ar: 'الأحمدي'),
    ],
    'Qatar': [
      (en: 'Doha', ar: 'الدوحة'),
      (en: 'Al Rayyan', ar: 'الريان'),
      (en: 'Al Wakrah', ar: 'الوكرة'),
      (en: 'Al Khor', ar: 'الخور'),
      (en: 'Al Shamal', ar: 'الشمال'),
    ],
    'Bahrain': [
      (en: 'Manama', ar: 'المنامة'),
      (en: 'Muharraq', ar: 'المحرق'),
      (en: 'Riffa', ar: 'الرفاع'),
      (en: 'Northern Governorate', ar: 'المحافظة الشمالية'),
      (en: 'Southern Governorate', ar: 'المحافظة الجنوبية'),
    ],
    'Jordan': [
      (en: 'Amman', ar: 'عمان'),
      (en: 'Jordan Valley (Al Aghwar)', ar: 'الأغوار'),
      (en: 'Aqaba', ar: 'العقبة'),
      (en: 'Zarqa', ar: 'الزرقاء'),
      (en: 'Irbid', ar: 'إربد'),
      (en: 'Mafraq', ar: 'المفرق'),
    ],
  };

  /// Returns list of countries in Arabic or English.
  static List<String> getCountries(bool isAr) {
    return isAr ? countriesAr : countriesEn;
  }

  /// Finds canonical country key in [countriesEn] from an English or Arabic country name.
  static String? findCountryKey(String? country) {
    if (country == null || country.trim().isEmpty) return null;
    final c = country.trim().toLowerCase();

    for (int i = 0; i < countriesEn.length; i++) {
      if (countriesEn[i].toLowerCase() == c ||
          c.contains(countriesEn[i].toLowerCase()) ||
          countriesEn[i].toLowerCase().contains(c)) {
        return countriesEn[i];
      }
    }
    for (int i = 0; i < countriesAr.length; i++) {
      if (countriesAr[i].toLowerCase() == c ||
          c.contains(countriesAr[i].toLowerCase()) ||
          countriesAr[i].toLowerCase().contains(c)) {
        return countriesEn[i];
      }
    }
    return null;
  }

  /// Returns filtered list of cities for the selected country.
  static List<String> getCities(String? country, bool isAr) {
    final key = findCountryKey(country);
    if (key == null) return const [];
    final cities = citiesByCountry[key];
    if (cities == null) return const [];
    return cities.map((c) => isAr ? c.ar : c.en).toList();
  }

  /// Combines country and city into a unified storage location string.
  static String combineLocation({required String country, String? city}) {
    final countryKey = findCountryKey(country) ?? country.trim();
    if (city == null || city.trim().isEmpty) {
      return countryKey;
    }
    // Convert city to English if it was selected in Arabic
    final cities = citiesByCountry[countryKey];
    String cityEn = city.trim();
    if (cities != null) {
      for (final c in cities) {
        if (c.ar == city.trim() || c.en.toLowerCase() == city.trim().toLowerCase()) {
          cityEn = c.en;
          break;
        }
      }
    }
    return '$cityEn, $countryKey';
  }

  /// Parses a saved location string into separate country and city.
  static ({String? country, String? city}) parseLocation(
      String? location, bool isAr) {
    if (location == null || location.trim().isEmpty) {
      return (country: null, city: null);
    }
    final raw = location.trim();
    final parts = raw.split(RegExp(r'[,،]')).map((p) => p.trim()).toList();

    String? foundCountryKey;
    String? foundCityName;

    if (parts.length >= 2) {
      // e.g. "Cairo, Egypt" -> city is parts[0], country is parts[1]
      foundCountryKey = findCountryKey(parts[1]) ?? findCountryKey(parts[0]);
      final potentialCity = foundCountryKey == findCountryKey(parts[1])
          ? parts[0]
          : parts[1];
      foundCityName = potentialCity;
    } else {
      foundCountryKey = findCountryKey(raw);
    }

    if (foundCountryKey == null) {
      return (country: null, city: null);
    }

    final countryIdx = countriesEn.indexOf(foundCountryKey);
    final countryName = isAr
        ? (countryIdx != -1 ? countriesAr[countryIdx] : foundCountryKey)
        : foundCountryKey;

    String? cityName;
    if (foundCityName != null && foundCityName.isNotEmpty) {
      final cities = citiesByCountry[foundCountryKey];
      if (cities != null) {
        for (final c in cities) {
          if (c.en.toLowerCase() == foundCityName.toLowerCase() ||
              c.ar == foundCityName) {
            cityName = isAr ? c.ar : c.en;
            break;
          }
        }
      }
      cityName ??= foundCityName;
    }

    return (country: countryName, city: cityName);
  }

  /// Converts a country/city location into the current app language.
  static String? normalizeToLanguage(String? location, bool isAr) {
    if (location == null || location.trim().isEmpty) return null;
    final parsed = parseLocation(location, isAr);
    if (parsed.country == null) {
      return location;
    }
    if (parsed.city != null && parsed.city!.isNotEmpty) {
      return isAr
          ? '${parsed.city}، ${parsed.country}'
          : '${parsed.city}, ${parsed.country}';
    }
    return parsed.country;
  }

  /// Always returns the English name for a location, used by weather API.
  static String normalizeToEnglish(String location) {
    final parsed = parseLocation(location, false);
    if (parsed.country == null) {
      return location.trim();
    }
    if (parsed.city != null && parsed.city!.isNotEmpty) {
      return '${parsed.city}, ${parsed.country}';
    }
    return parsed.country!;
  }
}
