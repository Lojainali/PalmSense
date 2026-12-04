class LocalizedPhotoText {
  final String en;
  final String ar;
  const LocalizedPhotoText({required this.en, required this.ar});

  String text(bool isArabic) => isArabic ? ar : en;
  Map<String, dynamic> toJson() => {'en': en, 'ar': ar};

  factory LocalizedPhotoText.fromJson(Object? value) {
    if (value is! Map ||
        value['en'] is! String ||
        value['ar'] is! String ||
        (value['en'] as String).trim().isEmpty ||
        (value['ar'] as String).trim().isEmpty) {
      throw const FormatException('Missing bilingual photo analysis text');
    }
    return LocalizedPhotoText(
        en: value['en'] as String, ar: value['ar'] as String);
  }
}

class PhotoObservation {
  final LocalizedPhotoText description;
  final LocalizedPhotoText location;
  const PhotoObservation({required this.description, required this.location});

  Map<String, dynamic> toJson() => {
        'description': description.toJson(),
        'location': location.toJson(),
      };

  factory PhotoObservation.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid photo observation');
    return PhotoObservation(
      description: LocalizedPhotoText.fromJson(value['description']),
      location: LocalizedPhotoText.fromJson(value['location']),
    );
  }
}

class PhotoAnalysis {
  final String status;
  final String? reason;
  final int? retryAfterSeconds;
  final bool retryAfterIsEstimate;
  final String? provider;
  final String? model;
  final String? leafVisible;
  final String? quality;

  /// Whether the photo shows a date palm; descriptions from before
  /// 2026-11-04 have no answer.
  final String? datePalm;
  final LocalizedPhotoText? summary;
  final LocalizedPhotoText? interpretation;
  final List<PhotoObservation> observations;
  final List<LocalizedPhotoText> limitations;
  final List<LocalizedPhotoText> nextSteps;

  const PhotoAnalysis._({
    required this.status,
    this.reason,
    this.retryAfterSeconds,
    this.retryAfterIsEstimate = false,
    this.provider,
    this.model,
    this.leafVisible,
    this.quality,
    this.datePalm,
    this.summary,
    this.interpretation,
    this.observations = const [],
    this.limitations = const [],
    this.nextSteps = const [],
  });

  const PhotoAnalysis.unavailable(String reason,
      {int? retryAfterSeconds, bool retryAfterIsEstimate = false})
      : this._(
            status: 'unavailable',
            reason: reason,
            retryAfterSeconds: retryAfterSeconds,
            retryAfterIsEstimate: retryAfterIsEstimate);

  bool get isReady => status == 'ready';
  bool get unsuitable =>
      isReady && (leafVisible == 'no' || quality == 'unusable');

  /// The description says the photo clearly shows another kind of plant.
  bool get notDatePalm => isReady && !unsuitable && datePalm == 'no';
  bool get canRetry =>
      !isReady &&
      const {
        'timeout',
        'rate_limit',
        'service_error',
        'invalid_response',
        'in_progress',
      }.contains(reason);

  Map<String, dynamic> toJson() => isReady
      ? {
          'status': status,
          'schemaVersion': 1,
          'provider': provider,
          'model': model,
          'imageAssessment': {
            'leafVisible': leafVisible,
            'quality': quality,
            if (datePalm != null) 'datePalm': datePalm,
          },
          'summary': summary!.toJson(),
          'observations': observations.map((item) => item.toJson()).toList(),
          'interpretation': interpretation!.toJson(),
          'limitations': limitations.map((item) => item.toJson()).toList(),
          'nextSteps': nextSteps.map((item) => item.toJson()).toList(),
        }
      : {
          'status': status,
          'reason': reason,
          if (reason == 'rate_limit' && retryAfterSeconds != null) ...{
            'retryAfterSeconds': retryAfterSeconds,
            'retryAfterIsEstimate': retryAfterIsEstimate,
          },
        };

  factory PhotoAnalysis.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid photo analysis');
    if (value['status'] == 'unavailable') {
      final reason = value['reason'] is String
          ? value['reason'] as String
          : 'service_error';
      final wait = value['retryAfterSeconds'];
      final validWait =
          reason == 'rate_limit' && wait is int && wait >= 1 && wait <= 86400;
      return PhotoAnalysis.unavailable(reason,
          retryAfterSeconds: validWait ? wait : null,
          retryAfterIsEstimate:
              validWait && value['retryAfterIsEstimate'] == true);
    }
    final assessment = value['imageAssessment'];
    if (value['status'] != 'ready' ||
        value['schemaVersion'] != 1 ||
        value['provider'] is! String ||
        value['model'] is! String ||
        assessment is! Map ||
        !const ['yes', 'no', 'uncertain'].contains(assessment['leafVisible']) ||
        !const ['adequate', 'limited', 'unusable']
            .contains(assessment['quality']) ||
        !const [null, 'yes', 'no', 'uncertain']
            .contains(assessment['datePalm'])) {
      throw const FormatException('Invalid photo analysis assessment');
    }
    List<T> parseList<T>(String key, T Function(Object?) parse) {
      final list = value[key];
      if (list is! List || list.length > 20) {
        throw const FormatException('Invalid photo analysis list');
      }
      return List<T>.unmodifiable(list.map(parse));
    }

    return PhotoAnalysis._(
      status: 'ready',
      provider: value['provider'] as String,
      model: value['model'] as String,
      leafVisible: assessment['leafVisible'] as String,
      quality: assessment['quality'] as String,
      datePalm: assessment['datePalm'] as String?,
      summary: LocalizedPhotoText.fromJson(value['summary']),
      interpretation: LocalizedPhotoText.fromJson(value['interpretation']),
      observations: parseList('observations', PhotoObservation.fromJson),
      limitations: parseList('limitations', LocalizedPhotoText.fromJson),
      nextSteps: parseList('nextSteps', LocalizedPhotoText.fromJson),
    );
  }

  /// An optional malformed explanation must not discard a valid classification.
  static PhotoAnalysis? optional(Object? value) {
    if (value == null) return null;
    try {
      return PhotoAnalysis.fromJson(value);
    } on FormatException {
      return const PhotoAnalysis.unavailable('invalid_response');
    }
  }
}

/// Whether the AI's photo description, written without the model's result,
/// matches the typical signs of the predicted disease. A visual consistency
/// check, not a diagnosis.
class PredictionCheck {
  static const verdicts = {
    'consistent',
    'partly_consistent',
    'not_consistent',
    'cannot_tell',
  };

  final String status;
  final String? reason;
  final String? verdict;
  final LocalizedPhotoText? explanation;

  const PredictionCheck._({
    required this.status,
    this.reason,
    this.verdict,
    this.explanation,
  });

  const PredictionCheck.unavailable(String reason)
      : this._(status: 'unavailable', reason: reason);

  bool get isReady => status == 'ready';
  bool get canRetry =>
      !isReady &&
      const {
        'timeout',
        'rate_limit',
        'service_error',
        'invalid_response',
        'in_progress',
        'analysis_not_ready',
      }.contains(reason);

  Map<String, dynamic> toJson() => isReady
      ? {
          'status': status,
          'schemaVersion': 1,
          'verdict': verdict,
          'reason': explanation!.toJson(),
        }
      : {'status': status, 'reason': reason};

  factory PredictionCheck.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid prediction check');
    if (value['status'] == 'unavailable') {
      return PredictionCheck.unavailable(value['reason'] is String
          ? value['reason'] as String
          : 'service_error');
    }
    if (value['status'] != 'ready' ||
        value['schemaVersion'] != 1 ||
        !verdicts.contains(value['verdict'])) {
      throw const FormatException('Invalid prediction check verdict');
    }
    return PredictionCheck._(
      status: 'ready',
      verdict: value['verdict'] as String,
      explanation: LocalizedPhotoText.fromJson(value['reason']),
    );
  }

  /// A malformed check must not discard the scan or its explanation.
  static PredictionCheck? optional(Object? value) {
    if (value == null) return null;
    try {
      return PredictionCheck.fromJson(value);
    } on FormatException {
      return const PredictionCheck.unavailable('invalid_response');
    }
  }
}
