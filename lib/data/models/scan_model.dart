import 'package:flutter/material.dart';
import 'disease_model.dart';
import 'photo_analysis_model.dart';
import '../mock/mock_data.dart';

/// One of the paper's models and the class it chose on its own; the scan's
/// result is the average of all of them.
class ModelAnswer {
  final String model;
  final String label;
  final double confidence;

  const ModelAnswer(
      {required this.model, required this.label, required this.confidence});

  /// The server's "individualPredictions": model name -> {predictedClass,
  /// confidence}. Entries with an unknown class or a bad number are skipped.
  static List<ModelAnswer> listFrom(Object? json) {
    if (json is! Map) return const [];
    final answers = <ModelAnswer>[];
    json.forEach((model, value) {
      if (model is! String || value is! Map) return;
      final label = ScanModel.classifierLabel(value['predictedClass']);
      final confidence = value['confidence'];
      if (label == null ||
          confidence is! num ||
          !confidence.isFinite ||
          confidence < 0 ||
          confidence > 100) {
        return;
      }
      answers.add(ModelAnswer(
          model: model, label: label, confidence: confidence.toDouble()));
    });
    return List.unmodifiable(answers);
  }
}

/// The server's verdict on whether a result can be trusted (since
/// 2026-12-02). The models always pick one of their four classes, even for a
/// keyboard, so the server reports a photo with no palm leaf in it.
class ScanReliability {
  final bool reliable;

  /// not_a_palm_leaf; null when [reliable] or the reason is one this app
  /// does not know.
  final String? reason;

  const ScanReliability({required this.reliable, this.reason});

  static const reasons = {'not_a_palm_leaf'};

  /// Reasons no longer shown: not_like_training_photos (test scans of
  /// 2026-12-02, with a threshold that wrongly flagged real leaf photos) and
  /// models_disagree (warning removed by the owner on 2026-12-03).
  static const _retired = {'not_like_training_photos', 'models_disagree'};

  /// Null when the server sent none (older servers and scans) or it is malformed.
  static ScanReliability? optional(Object? json) {
    if (json is! Map || json['reliable'] is! bool) return null;
    final reliable = json['reliable'] as bool;
    final reason = json['reason'];
    if (reliable || _retired.contains(reason)) {
      return const ScanReliability(reliable: true);
    }
    return ScanReliability(
        reliable: false,
        reason: reason is String && reasons.contains(reason) ? reason : null);
  }

  Map<String, dynamic> toJson() => {'reliable': reliable, 'reason': reason};
}

class ScanModel {
  final String id;
  final DiseaseModel disease;
  final String blockLabel;
  final String dateLabel;
  final String timeAgo;
  final double confidence;
  final String? imagePath;
  final String? predictedClass;
  final List<DifferentialResult> modelProbabilities;
  final String? imageSha256;
  final PhotoAnalysis? photoAnalysis;

  /// Whether the photo description matches the predicted disease's signs.
  final PredictionCheck? predictionCheck;

  /// When the server saved the scan, in UTC; null when it was not sent.
  final DateTime? savedAt;

  /// Each model's own answer; empty for scans from before 2026-11-02.
  final List<ModelAnswer> modelAnswers;

  /// Whether the server trusts the result; null for scans from before 2026-12-02.
  final ScanReliability? reliability;

  /// The server found no palm leaf in the photo, so it has no diagnosis.
  bool get notPalmLeaf => reliability?.reason == 'not_a_palm_leaf';

  /// A disease result: not Healthy, and the photo did show a palm leaf.
  bool get isDiseaseResult => disease.id != 'healthy' && !notPalmLeaf;

  /// What a scan whose photo shows no palm leaf is listed as.
  static const DiseaseModel noPalmLeaf = DiseaseModel(
    id: 'no_palm_leaf',
    nameEn: 'No palm leaf found',
    nameAr: 'لم يتم العثور على ورقة نخيل',
    scientificName: '',
    severity: 'Unknown',
    recordedCases: 0,
    icon: Icons.image_not_supported_outlined,
    swatch: Colors.grey,
  );

  /// The classifier's disease, or [noPalmLeaf] when the server found none.
  static DiseaseModel resultDisease(String label,
          List<DifferentialResult> probabilities, ScanReliability? reliability) =>
      reliability?.reason == 'not_a_palm_leaf'
          ? noPalmLeaf
          : classifierDisease(label, probabilities);

  const ScanModel({
    required this.id,
    required this.disease,
    required this.blockLabel,
    required this.dateLabel,
    required this.timeAgo,
    required this.confidence,
    this.imagePath,
    this.predictedClass,
    this.modelProbabilities = const [],
    this.imageSha256,
    this.photoAnalysis,
    this.predictionCheck,
    this.savedAt,
    this.modelAnswers = const [],
    this.reliability,
  });

  /// Whether the models chose different classes for this photo. This is what
  /// they answered, not a measured uncertainty.
  bool get modelsDisagree =>
      modelAnswers.map((answer) => answer.label).toSet().length > 1;

  static final RegExp _zoneSuffix = RegExp(r'(Z|[+-]\d{2}:?\d{2})$');

  /// The backend writes UTC without a zone: `createdAt`, or older rows'
  /// `dateLabel` + `timeLabel`.
  static DateTime? savedAtFrom(Map<dynamic, dynamic> json) {
    final created = json['createdAt'];
    if (created is String && created.trim().isNotEmpty) {
      final text = created.trim();
      final parsed =
          DateTime.tryParse(_zoneSuffix.hasMatch(text) ? text : '${text}Z');
      if (parsed != null) return parsed.toUtc();
    }
    final date = json['dateLabel'];
    final time = json['timeLabel'];
    if (date is String && time is String) {
      return DateTime.tryParse('${date.trim()}T${time.trim()}Z')?.toUtc();
    }
    return null;
  }

  /// Save date in the phone's time zone, or the server label when unknown.
  String get localDateLabel {
    final local = savedAt?.toLocal();
    if (local == null) return dateLabel;
    return '${local.year}-${_twoDigits(local.month)}-${_twoDigits(local.day)}';
  }

  /// Save time (HH:mm) in the phone's time zone, or empty when unknown.
  String get localTimeLabel {
    final local = savedAt?.toLocal();
    if (local == null) return '';
    return '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
  }

  /// Local date and time together, e.g. "2026-10-22 01:28".
  String get localSavedLabel => [localDateLabel, localTimeLabel]
      .where((part) => part.isNotEmpty)
      .join(' ');

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  /// The same scan, shown with the photo kept on this phone.
  ScanModel withImagePath(String path) => ScanModel(
        id: id,
        disease: disease,
        blockLabel: blockLabel,
        dateLabel: dateLabel,
        timeAgo: timeAgo,
        confidence: confidence,
        imagePath: path,
        predictedClass: predictedClass,
        modelProbabilities: modelProbabilities,
        imageSha256: imageSha256,
        photoAnalysis: photoAnalysis,
        predictionCheck: predictionCheck,
        savedAt: savedAt,
        modelAnswers: modelAnswers,
        reliability: reliability,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'diseaseId': disease.id,
        'diseaseName': disease.name,
        'blockLabel': blockLabel,
        'dateLabel': dateLabel,
        'timeAgo': timeAgo,
        'confidence': confidence,
        'imagePath': imagePath,
        'predictedClass': predictedClass ?? disease.nameEn,
        'imageSha256': imageSha256,
        if (savedAt != null) 'createdAt': savedAt!.toUtc().toIso8601String(),
        if (photoAnalysis != null) 'photoAnalysis': photoAnalysis!.toJson(),
        if (predictionCheck != null)
          'predictionCheck': predictionCheck!.toJson(),
        'differential': modelProbabilities
            .map((row) => {
                  'name': row.name,
                  'confidence': row.confidence,
                })
            .toList(),
        if (reliability != null) 'reliability': reliability!.toJson(),
        if (modelAnswers.isNotEmpty)
          'individualPredictions': {
            for (final answer in modelAnswers)
              answer.model: {
                'predictedClass': answer.label,
                'confidence': answer.confidence,
              },
          },
      };

  /// Normalizes one of the five classifier outputs, or returns null.
  static String? classifierLabel(Object? value) {
    if (value is! String) return null;
    final clean =
        value.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim().toLowerCase();
    return switch (clean) {
      'black scorch' => 'Black Scorch',
      'fusarium wilt' => 'Fusarium Wilt',
      'rachis blight' => 'Rachis Blight',
      'healthy sample' || 'healthy' => 'Healthy',
      'leaf spots' => 'Leaf Spots',
      _ => null,
    };
  }

  /// Model-faithful entry: generic "Leaf Spots" is never a species diagnosis,
  /// and severity is not measured by the classifier.
  static DiseaseModel classifierDisease(
      String label, List<DifferentialResult> probabilities) {
    final base = MockData.resolveDisease(label);
    final generic = label == 'Leaf Spots' || label == 'Healthy';
    return DiseaseModel(
      id: label == 'Leaf Spots' ? 'leaf_spots' : base.id,
      nameEn: label,
      nameAr: switch (label) {
        'Healthy' => 'سليم حسب توقع الموديل',
        'Leaf Spots' => 'تبقعات الأوراق',
        'Black Scorch' => 'اللفحة السوداء',
        'Fusarium Wilt' => 'ذبول الفيوزاريوم',
        _ => 'لفحة محور السعفة',
      },
      scientificName: '',
      severity: 'Unknown',
      recordedCases: 0,
      descriptionEn: generic ? '' : base.descriptionEn,
      descriptionAr: '',
      recommendedActionsEn: generic ? const [] : base.recommendedActionsEn,
      recommendedActionsAr: generic ? const [] : base.recommendedActionsAr,
      icon: base.icon,
      swatch: base.swatch,
      differentialAnalysis: probabilities,
    );
  }

  factory ScanModel.fromJson(Map<String, dynamic> json) {
    final rawName = json['predictedClass'] as String? ??
        json['diseaseName'] as String? ??
        json['diseaseId'] as String? ??
        'healthy';
    final label = classifierLabel(rawName);

    // If differential analysis is present in json, parse it
    List<DifferentialResult> diffs = const [];
    if (json['differential'] is List) {
      diffs = (json['differential'] as List).map((d) {
        final name = d['name']?.toString() ?? '';
        return DifferentialResult(
          name: classifierLabel(name) ?? name,
          confidence: (d['confidence'] as num?)?.toDouble() ?? 0.0,
        );
      }).toList();
    }

    final reliability = ScanReliability.optional(json['reliability']);
    return ScanModel(
      id: json['id'] as String? ?? '',
      disease: label != null
          ? resultDisease(label, diffs, reliability)
          : _libraryDisease(rawName, diffs),
      blockLabel: json['blockLabel'] as String? ?? 'Block A',
      dateLabel: json['dateLabel'] as String? ?? 'Today',
      timeAgo: json['timeLabel'] as String? ??
          json['timeAgo'] as String? ??
          'Just now',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      imagePath: json['imagePath'] as String?,
      predictedClass: label ?? rawName,
      modelProbabilities: diffs,
      imageSha256: json['imageSha256'] as String?,
      photoAnalysis: PhotoAnalysis.optional(json['photoAnalysis']),
      predictionCheck: PredictionCheck.optional(json['predictionCheck']),
      savedAt: savedAtFrom(json),
      modelAnswers: ModelAnswer.listFrom(json['individualPredictions']),
      reliability: reliability,
    );
  }

  /// Legacy rows saved under a library name keep their library entry.
  static DiseaseModel _libraryDisease(
      String rawName, List<DifferentialResult> diffs) {
    final baseDisease = MockData.resolveDisease(rawName);
    return DiseaseModel(
      id: baseDisease.id,
      nameEn: baseDisease.nameEn,
      nameAr: baseDisease.nameAr,
      scientificName: baseDisease.scientificName,
      severity: baseDisease.severity,
      recordedCases: baseDisease.recordedCases,
      descriptionEn: baseDisease.descriptionEn,
      descriptionAr: baseDisease.descriptionAr,
      imageUrl: baseDisease.imageUrl,
      causeEn: baseDisease.causeEn,
      causeAr: baseDisease.causeAr,
      symptomsEn: baseDisease.symptomsEn,
      symptomsAr: baseDisease.symptomsAr,
      preventionAndControlEn: baseDisease.preventionAndControlEn,
      preventionAndControlAr: baseDisease.preventionAndControlAr,
      humanImpactEn: baseDisease.humanImpactEn,
      humanImpactAr: baseDisease.humanImpactAr,
      icon: baseDisease.icon,
      swatch: baseDisease.swatch,
      recommendedActionsEn: baseDisease.recommendedActionsEn,
      recommendedActionsAr: baseDisease.recommendedActionsAr,
      differentialAnalysis: diffs,
    );
  }
}

class AlertModel {
  final String diseaseName;
  final String blockLabel;
  final String severity;

  const AlertModel({
    required this.diseaseName,
    required this.blockLabel,
    required this.severity,
  });
}
