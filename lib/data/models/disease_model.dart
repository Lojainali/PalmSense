import 'package:flutter/material.dart';

class DiseaseModel {
  final String id;
  final String nameEn;
  final String nameAr;
  final String scientificName;
  final String severity;
  final int recordedCases;
  final String descriptionEn;
  final String descriptionAr;
  final String imageUrl;
  final String causeEn;
  final String causeAr;
  final String symptomsEn;
  final String symptomsAr;
  final List<String> preventionAndControlEn;
  final List<String> preventionAndControlAr;
  final String humanImpactEn;
  final String humanImpactAr;
  final IconData icon;
  final Color swatch;
  final List<String> recommendedActionsEn;
  final List<String> recommendedActionsAr;
  final List<DifferentialResult> differentialAnalysis;

  const DiseaseModel({
    required this.id,
    this.nameEn = '',
    this.nameAr = '',
    required this.scientificName,
    required this.severity,
    required this.recordedCases,
    this.descriptionEn = '',
    this.descriptionAr = '',
    this.imageUrl = '',
    this.causeEn = '',
    this.causeAr = '',
    this.symptomsEn = '',
    this.symptomsAr = '',
    this.preventionAndControlEn = const [],
    this.preventionAndControlAr = const [],
    this.humanImpactEn = '',
    this.humanImpactAr = '',
    required this.icon,
    required this.swatch,
    this.recommendedActionsEn = const [],
    this.recommendedActionsAr = const [],
    this.differentialAnalysis = const [],
  });

  // Localized Helper Methods
  String getName([bool isAr = false]) =>
      (isAr && nameAr.isNotEmpty) ? nameAr : nameEn;
  String getDescription([bool isAr = false]) =>
      (isAr && descriptionAr.isNotEmpty) ? descriptionAr : descriptionEn;
  String getCause([bool isAr = false]) =>
      (isAr && causeAr.isNotEmpty) ? causeAr : causeEn;
  String getSymptoms([bool isAr = false]) =>
      (isAr && symptomsAr.isNotEmpty) ? symptomsAr : symptomsEn;
  List<String> getPreventionAndControl([bool isAr = false]) =>
      (isAr && preventionAndControlAr.isNotEmpty)
          ? preventionAndControlAr
          : preventionAndControlEn;
  String getHumanImpact([bool isAr = false]) =>
      (isAr && humanImpactAr.isNotEmpty) ? humanImpactAr : humanImpactEn;
  List<String> getRecommendedActions([bool isAr = false]) =>
      (isAr && recommendedActionsAr.isNotEmpty)
          ? recommendedActionsAr
          : recommendedActionsEn;

  // Backward compatibility getters
  String get name => nameEn;
  String get description => descriptionEn;
  String get cause => causeEn;
  String get symptoms => symptomsEn;
  List<String> get preventionAndControl => preventionAndControlEn;
  String get humanImpact => humanImpactEn;
  List<String> get recommendedActions => recommendedActionsEn;
}

class DifferentialResult {
  final String name;
  final double confidence; // 0-100

  const DifferentialResult({required this.name, required this.confidence});
}
