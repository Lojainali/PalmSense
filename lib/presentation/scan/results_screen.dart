import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/models/photo_analysis_model.dart';
import '../../data/models/scan_model.dart';
import '../../data/repositories/device_speech.dart';
import '../../data/repositories/photo_analysis_repository.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/read_aloud/read_aloud_cubit.dart';
import 'listen_button.dart';
import 'photo_analysis_panel.dart';
import 'prediction_color.dart';

class ResultsScreen extends StatefulWidget {
  final ScanModel scan;

  /// The signed-in account, sent with the explanation and comparison requests.
  final String userEmail;
  final PhotoAnalysisRepository? photoAnalysisRepository;

  /// The voice of the listen buttons; the phone's own when null.
  final DeviceSpeech? speech;
  const ResultsScreen(
      {super.key,
      required this.scan,
      required this.userEmail,
      this.photoAnalysisRepository,
      this.speech});
  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  late PhotoAnalysisRepository _repository;
  PhotoAnalysis? _analysis;
  bool _loading = false;
  int _attempt = 0;
  Timer? _retryTimer;
  int _retrySecondsRemaining = 0;
  ScanModel get scan => widget.scan;
  bool get _hasImage =>
      scan.imagePath != null && File(scan.imagePath!).existsSync();
  bool get _canRequest => _hasImage && scan.imageSha256?.isNotEmpty == true;

  @override
  void initState() {
    super.initState();
    _repository = widget.photoAnalysisRepository ?? PhotoAnalysisRepository();
    _prepareAnalysis();
  }

  @override
  void didUpdateWidget(covariant ResultsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scan != scan ||
        oldWidget.userEmail != widget.userEmail ||
        oldWidget.photoAnalysisRepository != widget.photoAnalysisRepository) {
      _attempt++;
      _repository.cancelPending();
      _repository = widget.photoAnalysisRepository ?? PhotoAnalysisRepository();
      _prepareAnalysis();
    }
  }

  void _prepareAnalysis() {
    _retryTimer?.cancel();
    _retrySecondsRemaining = 0;
    _analysis = scan.photoAnalysis;
    _loading = false;
    if (_analysis?.isReady == true) return;
    if (scan.imageSha256?.isNotEmpty != true) {
      _analysis ??= const PhotoAnalysis.unavailable('legacy_scan');
    } else if (!_hasImage) {
      _analysis ??= const PhotoAnalysis.unavailable('image_unavailable');
    } else {
      unawaited(_loadAnalysis());
    }
  }

  Future<void> _loadAnalysis() async {
    if (_loading || !_canRequest || _retrySecondsRemaining > 0) return;
    final attempt = ++_attempt;
    setState(() => _loading = true);
    try {
      final result = await _repository.analyze(
          scanId: scan.id,
          imageFile: File(scan.imagePath!),
          userEmail: widget.userEmail);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _analysis = result;
        _loading = false;
        _startRetryWait(result);
      });
    } on PhotoAnalysisCancelled {
      // A disposed or replaced result must not receive an older photo's text.
    } catch (_) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _analysis = const PhotoAnalysis.unavailable('service_error');
        _loading = false;
      });
    }
  }

  void _startRetryWait(PhotoAnalysis result) {
    _retryTimer?.cancel();
    final seconds =
        result.reason == 'rate_limit' ? result.retryAfterSeconds ?? 0 : 0;
    _retrySecondsRemaining = seconds;
    if (seconds <= 0) return;
    _retryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // tick includes skipped intervals if the app was in the background.
      final remaining = (seconds - timer.tick).clamp(0, seconds);
      if (!mounted || remaining == 0) timer.cancel();
      if (mounted) setState(() => _retrySecondsRemaining = remaining);
      // Expiry only enables the button. A new request must be explicit.
    });
  }

  @override
  void dispose() {
    _attempt++;
    _retryTimer?.cancel();
    _repository.cancelPending();
    super.dispose();
  }

  String _name(String raw, bool isAr) {
    final clean = raw.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim();
    final name = clean.toLowerCase() == 'healthy sample' ? 'Healthy' : clean;
    if (!isAr) return name;
    return switch (name.toLowerCase()) {
      'healthy' => 'سليم حسب توقع الموديل',
      'leaf spots' => 'تبقعات الأوراق',
      'fusarium wilt' => 'ذبول الفيوزاريوم',
      'black scorch' => 'اللفحة السوداء',
      'rachis blight' => 'لفحة محور السعفة',
      _ => name,
    };
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
      create: (_) => ReadAloudCubit(speech: widget.speech),
      child: BlocBuilder<LanguageCubit, String>(builder: (context, language) {
        final isAr = language.toLowerCase().contains('ar');
        final rawName = scan.predictedClass ?? scan.disease.nameEn;
        // No palm leaf in the photo: no diagnosis, and one warning that says
        // so instead of the photo description's own warnings.
        final noLeaf = scan.notPalmLeaf;
        final healthy = !noLeaf && rawName.toLowerCase().startsWith('healthy');
        final unsuitable = !noLeaf && _analysis?.unsuitable == true;
        final notDatePalm = !noLeaf && _analysis?.notDatePalm == true;
        final color = predictionColor(
            healthy: healthy,
            unsuitable: unsuitable || notDatePalm || noLeaf);
        final description =
            !healthy ? scan.disease.descriptionEn : '';
        final predictedName =
            noLeaf ? scan.disease.getName(isAr) : _name(rawName, isAr);
        final careTitle =
            isAr ? 'معلومات ورعاية عامة' : 'General information and care';
        final careScope = isAr
            ? 'هذه معلومات عامة عن الفئة المتوقعة، وليست وصفًا للأعراض الظاهرة في صورتك.'
            : 'This information concerns the predicted category. It is not an analysis of visible symptoms in your photo.';
        final showDescription =
            description.isNotEmpty && !isAr && !unsuitable && !notDatePalm;
        final careAdvice = isAr
            ? 'إذا لاحظت بقعًا أو اصفرارًا أو جفافًا، التقط صورة مقربة وصورة للورقة كاملة. استشر متخصصًا زراعيًا لتأكيد السبب قبل اختيار العلاج.'
            : 'If you see spots, yellowing or drying, take a close-up and a full-leaf photo. Ask an agricultural specialist to confirm the cause before choosing treatment.';
        // A section heading with the listen button for its card.
        Widget titled(Text title, String card, List<String> lines) =>
            Row(children: [
              Expanded(child: title),
              ListenButton(card: card, lines: lines, isArabic: isAr),
            ]);
        Widget panel(List<Widget> children) => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(16)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children));
        // A warning above the result, with the listen button for its text.
        final unsuitableWarning = isAr
            ? 'الصورة غير مناسبة لتقييم مرض الورقة: الورقة غير ظاهرة أو الصورة غير قابلة للتقييم. لا تعتمد على تصنيف المرض أدناه، حتى لو ظهر توقع «سليم». التقط صورة واضحة للورقة وأعد الفحص.'
            : 'This photo is unsuitable for assessing leaf disease: a leaf is not visible or the image cannot be assessed. Do not rely on the classification below, including a Healthy prediction. Take a clear leaf photo and scan again.';
        final notDatePalmWarning = isAr
            ? 'لا تبدو هذه الصورة لنخلة تمر. الموديلات تعرف أمراض نخيل التمر فقط، فلا تعتمد على التصنيف أدناه. التقط صورة لورقة نخلة تمر وأعد الفحص.'
            : 'This photo does not look like a date palm. The models only know date palm diseases, so do not rely on the classification below. Take a photo of a date palm leaf and scan again.';
        final noLeafWarning = isAr
            ? 'لم يتم العثور على ورقة نخيل في هذه الصورة، لذلك لم يتم تشخيصها. التقط صورة مقرّبة وواضحة لورقة نخلة التمر وأعد الفحص.'
            : 'No date palm leaf was found in this photo, so it was not diagnosed. Take a clear close-up of a date palm leaf and scan again.';
        Widget warningBox(String key, String card, String text, Color background,
                Color foreground) =>
            Container(
                key: Key(key),
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: background, borderRadius: BorderRadius.circular(12)),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                          child: Text(text,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: foreground))),
                      ListenButton(card: card, lines: [text], isArabic: isAr),
                    ]));
        final colors = Theme.of(context).colorScheme;

        return Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              appBar: AppBar(
                  title: Text(isAr ? 'نتيجة الفحص' : 'Scan result'),
                  leading: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => Navigator.of(context)
                          .popUntil((route) => route.isFirst))),
              body: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text([scan.blockLabel, scan.localSavedLabel]
                            .where((s) => s.isNotEmpty)
                            .join(' • ')
                            .toArabicDigits(isAr)),
                        if (_hasImage) ...[
                          const SizedBox(height: 16),
                          ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.file(File(scan.imagePath!),
                                  width: double.infinity,
                                  height: 220,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Text(isAr
                                      ? 'الصورة غير متاحة'
                                      : 'Image unavailable'))),
                        ],
                        if (unsuitable) ...[
                          const SizedBox(height: 16),
                          warningBox(
                              'unsuitable-photo-warning',
                              'unsuitable-warning',
                              unsuitableWarning,
                              colors.errorContainer,
                              colors.onErrorContainer),
                        ],
                        if (noLeaf) ...[
                          const SizedBox(height: 16),
                          warningBox(
                              'no-palm-leaf-warning',
                              'no-palm-leaf',
                              noLeafWarning,
                              colors.errorContainer,
                              colors.onErrorContainer),
                        ],
                        if (notDatePalm) ...[
                          const SizedBox(height: 16),
                          warningBox(
                              'not-date-palm-warning',
                              'not-date-palm',
                              notDatePalmWarning,
                              colors.errorContainer,
                              colors.onErrorContainer),
                        ],
                        // Simple disease name display
                        const SizedBox(height: 16),
                        titled(
                            Text(
                                isAr ? 'نتيجة الفحص' : 'Scan result',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium),
                            'scan-result',
                            [
                              isAr ? 'نتيجة الفحص' : 'Scan result',
                              predictedName,
                            ]),
                        const SizedBox(height: 4),
                        panel([
                          Text(
                              (isAr ? 'نتيجة الفحص' : 'Scan result')
                                  .toUpperCase(),
                              style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(predictedName,
                              style: Theme.of(context).textTheme.titleLarge),
                        ]),
                        const SizedBox(height: 22),
                        PhotoAnalysisPanel(
                            analysis: _analysis,
                            loading: _loading,
                            isArabic: isAr,
                            retrySecondsRemaining: _retrySecondsRemaining,
                            onRetry: _canRequest
                                ? () => unawaited(_loadAnalysis())
                                : null),
                        // Recommended Actions (only for diseases, not healthy)
                        if (scan.disease
                            .getRecommendedActions(isAr)
                            .isNotEmpty) ...[
                          const SizedBox(height: 14),
                          titled(
                              Text(
                                  isAr
                                      ? 'الإجراءات الموصى بها'
                                      : 'Recommended Actions',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium),
                              'recommended-actions',
                              [
                                isAr
                                    ? 'الإجراءات الموصى بها'
                                    : 'Recommended Actions',
                                ...scan.disease.getRecommendedActions(isAr),
                              ]),
                          const SizedBox(height: 4),
                          panel([
                            for (final action
                                in scan.disease.getRecommendedActions(isAr))
                              Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('• ',
                                            style: TextStyle(
                                                color: color,
                                                fontWeight: FontWeight.w700)),
                                        Expanded(child: Text(action)),
                                      ])),
                          ]),
                        ],
                        const SizedBox(height: 14),
                        titled(
                            Text(careTitle,
                                style: Theme.of(context).textTheme.titleMedium),
                            'general-information',
                            [
                              careTitle,
                              careScope,
                              if (showDescription) description,
                              careAdvice,
                            ]),
                        const SizedBox(height: 4),
                        panel([
                          Text(careScope),
                          if (showDescription) ...[
                            const SizedBox(height: 12),
                            Text(description)
                          ],
                          const SizedBox(height: 12),
                          Text(careAdvice),
                        ]),
                        const SizedBox(height: 20),
                      ])),
            ));
      }));
}
