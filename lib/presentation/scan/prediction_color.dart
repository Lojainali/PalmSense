import 'package:flutter/material.dart';

/// One meaning on every screen: green for a Healthy prediction, amber for a
/// disease, grey only when the photo was found unsuitable or not of a date
/// palm. Confidence does not change the color: docs/MODEL_ACCURACY_REVIEW.md
/// asks for an independently validated threshold before the app calls a
/// result uncertain.
Color predictionColor({required bool healthy, bool unsuitable = false}) {
  if (unsuitable) return Colors.grey;
  return healthy ? Colors.green : Colors.amber.shade800;
}
