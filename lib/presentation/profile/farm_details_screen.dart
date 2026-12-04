import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/constants/countries.dart';
import '../../core/widgets/custom_dropdown_field.dart';
import '../../core/widgets/custom_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../data/mock/mock_data.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/weather/weather_cubit.dart';

class FarmDetailsScreen extends StatefulWidget {
  const FarmDetailsScreen({super.key});

  @override
  State<FarmDetailsScreen> createState() => _FarmDetailsScreenState();
}

class _FarmDetailsScreenState extends State<FarmDetailsScreen> {
  late final TextEditingController _farmNameController;
  late final TextEditingController _blocksController;
  late final TextEditingController _palmCountController;
  String? _selectedCountry;
  String? _selectedCity;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthCubit>().state.user ?? MockData.currentUser;
    final lang = context.read<LanguageCubit>().state;
    final isAr = lang.contains('ar') || lang.contains('العربية');
    _farmNameController = TextEditingController(text: user.farmName);
    _blocksController = TextEditingController(text: user.farmBlocks.toString());
    _palmCountController =
        TextEditingController(text: user.totalPalmCount?.toString() ?? '');
    final parsed = AppCountries.parseLocation(user.location, isAr);
    _selectedCountry = parsed.country;
    _selectedCity = parsed.city;
  }

  @override
  void dispose() {
    _farmNameController.dispose();
    _blocksController.dispose();
    _palmCountController.dispose();
    super.dispose();
  }

  /// Blank means "leave unchanged". Accepts "1,240" and Arabic-Indic digits;
  /// anything else, or a value below [min], is invalid.
  static ({bool valid, int? value}) _parseCount(String text,
      {required int min}) {
    final digits = text
        .replaceAll(RegExp(r'[\s,٬]'), '')
        .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
      final code = match[0]!.codeUnitAt(0);
      return String.fromCharCode(
          0x30 + code - (code >= 0x06F0 ? 0x06F0 : 0x0660));
    });
    if (digits.isEmpty) return (valid: true, value: null);
    final value =
        RegExp(r'^\d+$').hasMatch(digits) ? int.tryParse(digits) : null;
    if (value == null || value < min) return (valid: false, value: null);
    return (valid: true, value: value);
  }

  Future<void> _saveChanges(bool isAr) async {
    if (_saving) return;
    void show(String message) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    final country = (_selectedCountry ?? '').trim();
    if (_farmNameController.text.trim().isEmpty || country.isEmpty) {
      show(isAr
          ? 'اختر الدولة واملأ الحقول المطلوبة'
          : 'Please select country and fill required fields');
      return;
    }
    final locationVal = AppCountries.combineLocation(
      country: country,
      city: _selectedCity,
    );
    final blocks = _parseCount(_blocksController.text, min: 1);
    final palms = _parseCount(_palmCountController.text, min: 0);
    if (!blocks.valid || !palms.valid) {
      show(isAr
          ? 'أدخل أرقاماً صحيحة لعدد الكتل وعدد النخيل'
          : 'Enter whole numbers for blocks and palm count');
      return;
    }

    setState(() => _saving = true);
    final saved = await context.read<AuthCubit>().updateProfile(
          farmName: _farmNameController.text.trim(),
          location: locationVal,
          farmBlocks: blocks.value,
          totalPalmCount: palms.value,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!saved) {
      show(isAr
          ? 'لم يتم حفظ التغييرات. تحقق من الاتصال بالخادم وحاول مرة أخرى.'
          : 'Changes were not saved. Check the server connection and try again.');
      return;
    }

    // Refresh weather immediately for the newly saved farm location.
    context.read<WeatherCubit>().fetchWeather(location: locationVal);
    show(isAr ? 'تم حفظ تفاصيل المزرعة' : 'Farm details saved');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LanguageCubit, String>(
      builder: (context, lang) {
        final isAr = lang.contains('ar') || lang.contains('العربية');
        return Scaffold(
          appBar: AppBar(title: Text(isAr ? 'تفاصيل المزرعة' : 'Farm Details')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomTextField(
                  label: isAr ? 'اسم المزرعة' : 'Farm Name',
                  hint: isAr ? 'اسم المزرعة' : 'Farm name',
                  controller: _farmNameController,
                ),
                const SizedBox(height: 16),
                CustomDropdownField(
                  label: isAr ? 'الدولة' : 'Country',
                  hint: isAr ? 'اختر الدولة' : 'Select Country',
                  value: _selectedCountry,
                  items: AppCountries.getCountries(isAr),
                  onChanged: (val) {
                    setState(() {
                      _selectedCountry = val;
                      _selectedCity = null;
                    });
                  },
                ),
                if (_selectedCountry != null) ...[
                  const SizedBox(height: 16),
                  CustomDropdownField(
                    label: isAr ? 'المدينة / المنطقة' : 'City / Region',
                    hint: isAr ? 'اختر المدينة' : 'Select City',
                    value: _selectedCity,
                    items: AppCountries.getCities(_selectedCountry, isAr),
                    onChanged: (val) => setState(() => _selectedCity = val),
                  ),
                ],
                const SizedBox(height: 16),
                CustomTextField(
                  label: isAr ? 'عدد الكتل' : 'Number of Blocks',
                  hint: 'e.g. 6',
                  controller: _blocksController,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 16),
                CustomTextField(
                  label: isAr ? 'إجمالي عدد النخيل' : 'Total Palm Count',
                  hint: 'e.g. 1,240',
                  controller: _palmCountController,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 28),
                PrimaryButton(
                  label: isAr ? 'حفظ التغييرات' : 'Save Changes',
                  loading: _saving,
                  onPressed: () => _saveChanges(isAr),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
