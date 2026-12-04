import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../data/models/disease_model.dart';
import '../../data/models/scan_model.dart';
import '../../data/models/photo_analysis_model.dart';
import '../../data/repositories/scan_repository.dart';
import '../../core/routes/app_routes.dart';
import '../auth/auth_cubit.dart';
import 'scan_state.dart';

class ScanCubit extends Cubit<ScanState> {
  final ScanRepository _scanRepository;
  final AuthCubit? _authCubit;
  final ImagePicker _picker;
  bool _picking = false;
  int _attempt = 0;
  File? _lastImage;
  String userEmail;

  /// The block new scans are saved under, chosen on the scan sheet. Empty
  /// lets the server use "Block A".
  String blockLabel = '';

  ScanCubit({
    ScanRepository? scanRepository,
    AuthCubit? authCubit,
    ImagePicker? picker,
    this.userEmail = '',
  })  : _scanRepository = scanRepository ?? ScanRepository(),
        _authCubit = authCubit,
        _picker = picker ?? ImagePicker(),
        super(const ScanState());

  Future<void> capture() => _pick(ImageSource.camera);
  Future<void> pickFromGallery() => _pick(ImageSource.gallery);
  Future<void> captureDirect(BuildContext context) =>
      _pick(ImageSource.camera, context: context);
  Future<void> pickFromGalleryDirect(BuildContext context) =>
      _pick(ImageSource.gallery, context: context);

  Future<void> _pick(ImageSource source, {BuildContext? context}) async {
    if (isClosed || _picking || state.status == ScanStatus.analyzing) return;
    _picking = true;
    _lastImage = null;
    final attempt = _attempt;
    XFile? picked;
    try {
      // The cloud server refuses uploads over 4.5 MB, and the model looks at
      // 224 pixels, so a camera photo is shrunk to 1600 pixels at most.
      picked = await _picker.pickImage(
          source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    } catch (_) {
      if (!isClosed && attempt == _attempt) {
        emit(const ScanState(
            status: ScanStatus.failure,
            errorMessage:
                'Cannot open this image. Check camera or photo access and try again.'));
        if (context != null && context.mounted) _showFailure(context);
      }
      return;
    } finally {
      _picking = false;
    }
    if (picked == null || isClosed || attempt != _attempt) return;
    if (context == null) {
      await analyzeImage(File(picked.path));
      return;
    }
    if (!context.mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final dialog = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
            content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text('Analyzing palm leaf...')),
        ])),
      ),
    );
    unawaited(navigator.push(dialog));
    try {
      await analyzeImage(File(picked.path));
    } finally {
      if (navigator.mounted && dialog.isActive) navigator.removeRoute(dialog);
    }
    if (!context.mounted || isClosed) return;
    if (state.status == ScanStatus.success && state.result != null) {
      final owner = _authCubit?.state.user?.email;
      await Navigator.of(context)
          .pushNamed(AppRoutes.results, arguments: state.result);
      // The optional explanation can be saved after the initial prediction.
      if (_authCubit != null &&
          !_authCubit.isClosed &&
          owner != null &&
          _authCubit.state.user?.email == owner) {
        await _authCubit.refreshScanStats();
      }
    } else if (state.status == ScanStatus.failure) {
      _showFailure(context);
    }
  }

  void _showFailure(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(state.errorMessage ?? 'Scan could not be completed.')),
    );
  }

  Future<void> retry() async {
    final image = _lastImage;
    if (image != null) {
      await analyzeImage(image);
    } else {
      await pickFromGallery();
    }
  }

  Future<void> analyzeImage(File imageFile) async {
    if (isClosed || state.status == ScanStatus.analyzing) return;
    final attempt = ++_attempt;
    _lastImage = imageFile;
    emit(const ScanState(status: ScanStatus.analyzing));
    final owner = _authCubit?.state.user?.email ?? userEmail;
    try {
      final data = await _scanRepository.predictLeaf(
        imageFile: imageFile,
        userEmail: owner,
        blockLabel: blockLabel,
      );
      final result = _parseResult(data, imageFile.path);
      if (isClosed || attempt != _attempt) return;
      if (_authCubit != null &&
          (_authCubit.isClosed || _authCubit.state.user?.email != owner)) {
        emit(const ScanState());
        return;
      }
      _authCubit?.recordScan(userEmail: owner);
      emit(ScanState(status: ScanStatus.success, result: result));
    } catch (error) {
      if (isClosed || attempt != _attempt) return;
      final message = switch (error) {
        TimeoutException() =>
          'Analysis took too long. Check the connection and try again.',
        ScanRequestException() => error.message,
        FileSystemException() =>
          'This image is no longer accessible. Choose it again.',
        SocketException() ||
        http.ClientException() =>
          'Cannot reach the image analysis service. Start the server and reconnect your phone.',
        _ => 'The service returned an invalid result. Please try again.',
      };
      emit(ScanState(status: ScanStatus.failure, errorMessage: message));
    }
  }

  static String _label(Object? value) {
    if (value is! String) {
      throw const FormatException('Missing prediction label');
    }
    return ScanModel.classifierLabel(value) ??
        (throw const FormatException('Unknown model label'));
  }

  static double _score(Object? value) {
    if (value is! num || !value.isFinite || value < 0 || value > 100) {
      throw const FormatException('Invalid probability');
    }
    return value.toDouble();
  }

  ScanModel _parseResult(Map<String, dynamic> data, String imagePath) {
    final prediction = data['prediction'];
    final scan = data['scan'];
    if (data['status'] != 'success' ||
        prediction is! Map ||
        scan is! Map ||
        scan['id'] is! String ||
        (scan['id'] as String).isEmpty) {
      throw const FormatException('Invalid scan response');
    }
    final label = _label(prediction['predictedClass']);
    final confidence = _score(prediction['confidence']);
    // Five classes before 2026-11-02; the paper's models predict four, and the
    // server adds Rachis Blight at 0% for older apps.
    final rawDiffs = prediction['differential'];
    if (rawDiffs is! List || rawDiffs.length < 2 || rawDiffs.length > 5) {
      throw const FormatException('Missing model probabilities');
    }
    final diffs = rawDiffs.map((row) {
      if (row is! Map) throw const FormatException('Invalid probability entry');
      return DifferentialResult(
          name: _label(row['name']), confidence: _score(row['confidence']));
    }).toList()
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final sum = diffs.fold<double>(0, (total, row) => total + row.confidence);
    final winner = diffs.first.confidence;
    final selected = diffs.firstWhere((row) => row.name == label);
    if (diffs.map((row) => row.name).toSet().length != diffs.length ||
        (sum - 100).abs() > 0.1 ||
        (selected.confidence - winner).abs() > 0.05 ||
        (selected.confidence - confidence).abs() > 0.05) {
      throw const FormatException('Inconsistent model probabilities');
    }
    final reliability = ScanReliability.optional(prediction['reliability']);
    return ScanModel(
      id: scan['id'] as String,
      disease: ScanModel.resultDisease(label, diffs, reliability),
      blockLabel:
          scan['blockLabel'] is String ? scan['blockLabel'] as String : '',
      dateLabel: scan['dateLabel'] is String ? scan['dateLabel'] as String : '',
      timeAgo: 'Just now',
      confidence: confidence,
      imagePath: imagePath,
      predictedClass: label,
      modelProbabilities: diffs,
      imageSha256:
          scan['imageSha256'] is String ? scan['imageSha256'] as String : null,
      photoAnalysis: PhotoAnalysis.optional(scan['photoAnalysis']),
      savedAt: ScanModel.savedAtFrom(scan),
      modelAnswers: ModelAnswer.listFrom(prediction['individualPredictions']),
      reliability: reliability,
    );
  }

  void reset() {
    _attempt++;
    _scanRepository.cancelPending();
    _lastImage = null;
    if (!isClosed) emit(const ScanState());
  }

  @override
  Future<void> close() {
    _attempt++;
    _scanRepository.cancelPending();
    return super.close();
  }
}
