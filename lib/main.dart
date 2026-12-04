import 'dart:async';
import 'package:flutter/material.dart';
import 'app.dart';
import 'core/constants/api_constants.dart';
import 'data/repositories/app_preferences.dart';
import 'data/repositories/app_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await AppPreferences.load();
  // Where scan photos and profile pictures are kept on this phone.
  await AppStorage.load();
  // Silently auto-detect the active AI backend server in background
  unawaited(ApiConstants.autoDetectServer());
  runApp(PalmSenseApp(preferences: preferences));
}
