import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/data/repositories/scan_photo_store.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/scan/scan_cubit.dart';
import 'package:palmsense/logic/scan/scan_state.dart';

Map<String, dynamic> responseData() => {
      'status': 'success',
      'prediction': {
        'predictedClass': 'Healthy sample',
        'confidence': 93.0,
        'differential': [
          {'name': 'Healthy sample', 'confidence': 93.0},
          {'name': 'Leaf spots', 'confidence': 4.0},
          {'name': '6. Fusarium Wilt', 'confidence': 1.0},
          {'name': '4. Black Scorch', 'confidence': 1.0},
          {'name': '7. Rachis Blight', 'confidence': 1.0},
        ],
      },
      'scan': {'id': 'real-id', 'dateLabel': '2026-10-17', 'blockLabel': ''},
    };

/// The server since 2026-11-02: the average of the paper's three models over
/// four classes, Rachis Blight at 0% for older apps, and each model's answer.
Map<String, dynamic> paperResponseData() => {
      'status': 'success',
      'prediction': {
        'predictedClass': '4. Black Scorch',
        'confidence': 70.5,
        'differential': [
          {'name': '4. Black Scorch', 'confidence': 70.5},
          {'name': 'Leaf spots', 'confidence': 20.0},
          {'name': 'Healthy sample', 'confidence': 6.5},
          {'name': '6. Fusarium Wilt', 'confidence': 3.0},
          {'name': '7. Rachis Blight', 'confidence': 0.0},
        ],
        'modelsUsed': 3,
        'individualPredictions': {
          'Vision Transformer (ViT-B/16)': {
            'predictedClass': '4. Black Scorch',
            'confidence': 90.1,
          },
          'YOLO11 (yolo11n-cls)': {
            'predictedClass': '4. Black Scorch',
            'confidence': 75.4,
          },
          'CNN + SVM (ResNet-50 + SVM)': {
            'predictedClass': 'Leaf spots',
            'confidence': 51.2,
          },
        },
      },
      'scan': {'id': 'paper-id', 'dateLabel': '2026-11-02', 'blockLabel': ''},
    };

class StreamClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function() handler;
  bool closed = false;
  StreamClient(this.handler);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler();
  @override
  void close() => closed = true;
}

void main() {
  late Directory dir;
  late File image;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('palmsense_scan_');
    image = await File('${dir.path}/leaf.jpg').writeAsBytes([1, 2, 3]);
  });
  tearDown(() async => dir.delete(recursive: true));

  ScanRepository repository(http.Client Function() create,
          {Duration timeout = const Duration(seconds: 2),
          Future<String> Function()? discover}) =>
      ScanRepository(
          clientFactory: create,
          requestTimeout: timeout,
          photoStore: ScanPhotoStore(baseDirectory: () async => dir),
          discoverServer: discover ?? () async => 'http://localhost/api/v1');

  File keptPhoto(String id) =>
      File('${dir.path}${Platform.pathSeparator}scan_photos'
          '${Platform.pathSeparator}$id.img');

  test('a saved scan keeps a private copy of its photo; a failure does not',
      () async {
    final saved = ScanCubit(
        scanRepository: repository(() => MockClient(
            (_) async => http.Response(jsonEncode(responseData()), 200))));
    await saved.analyzeImage(image);
    expect(saved.state.status, ScanStatus.success);
    expect(await keptPhoto('real-id').readAsBytes(), [1, 2, 3]);
    await saved.close();

    final failed = ScanCubit(
        scanRepository: repository(
            () => MockClient((_) async => http.Response('{}', 500))));
    await keptPhoto('real-id').delete();
    await failed.analyzeImage(image);
    expect(failed.state.status, ScanStatus.failure);
    expect(await keptPhoto('real-id').exists(), isFalse);
    await failed.close();
  });

  test('real response preserves scores, image and scan ID', () async {
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient((request) async {
              expect(request.url.path, '/api/v1/predict');
              return http.Response(jsonEncode(responseData()), 200);
            })));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.success);
    expect(cubit.state.result!.id, 'real-id');
    expect(cubit.state.result!.confidence, 93);
    expect(cubit.state.result!.imagePath, image.path);
    expect(cubit.state.result!.disease.severity, 'Unknown');
    await cubit.close();
  });

  test("the paper models' result keeps each model's answer", () async {
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient(
            (_) async => http.Response(jsonEncode(paperResponseData()), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.success);
    final result = cubit.state.result!;
    expect(result.predictedClass, 'Black Scorch');
    expect(result.modelProbabilities.last.name, 'Rachis Blight');
    expect(result.modelAnswers.map((a) => '${a.model}=${a.label}'), [
      'Vision Transformer (ViT-B/16)=Black Scorch',
      'YOLO11 (yolo11n-cls)=Black Scorch',
      'CNN + SVM (ResNet-50 + SVM)=Leaf Spots',
    ]);
    await cubit.close();
  });

  test('four classes without the 0% row are accepted too', () async {
    final data = paperResponseData();
    final prediction = data['prediction'] as Map<String, dynamic>;
    (prediction['differential'] as List).removeLast();
    prediction.remove('individualPredictions');
    final cubit = ScanCubit(
        scanRepository: repository(() =>
            MockClient((_) async => http.Response(jsonEncode(data), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.success);
    expect(cubit.state.result!.modelProbabilities, hasLength(4));
    expect(cubit.state.result!.modelAnswers, isEmpty);
    await cubit.close();
  });

  test('a class listed twice is rejected', () async {
    final data = paperResponseData();
    final rows = (data['prediction'] as Map)['differential'] as List;
    rows[4] = {'name': 'Leaf spots', 'confidence': 0.0};
    final cubit = ScanCubit(
        scanRepository: repository(() =>
            MockClient((_) async => http.Response(jsonEncode(data), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.failure);
    await cubit.close();
  });

  test('a scan is sent with the block chosen on the scan sheet', () async {
    String? body;
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient((request) async {
              body = request.body;
              return http.Response(jsonEncode(responseData()), 200);
            })))
      ..blockLabel = 'Block C';
    await cubit.analyzeImage(image);
    expect(body, contains('name="blockLabel"\r\n\r\nBlock C\r\n'));
    await cubit.close();
  });

  test('new result keeps the server save time as UTC', () async {
    final data = responseData();
    (data['scan'] as Map<String, dynamic>)['createdAt'] =
        '2026-10-17T21:30:00.000001';
    final cubit = ScanCubit(
        scanRepository: repository(() =>
            MockClient((_) async => http.Response(jsonEncode(data), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.result!.savedAt,
        DateTime.utc(2026, 10, 17, 21, 30, 0, 0, 1));
    await cubit.close();
  });

  for (final status in [400, 413, 500, 503]) {
    test('HTTP $status becomes failure with no fabricated result', () async {
      final cubit = ScanCubit(
          scanRepository: repository(
              () => MockClient((_) async => http.Response('{}', status))));
      await cubit.analyzeImage(image);
      expect(cubit.state.status, ScanStatus.failure);
      expect(cubit.state.result, isNull);
      expect(cubit.state.errorMessage, isNotEmpty);
      await cubit.close();
    });
  }

  test('unknown labels do not silently become Healthy', () async {
    final data = responseData();
    (data['prediction'] as Map)['predictedClass'] = 'unrecognized';
    final cubit = ScanCubit(
        scanRepository: repository(() =>
            MockClient((_) async => http.Response(jsonEncode(data), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.failure);
    expect(cubit.state.result, isNull);
    await cubit.close();
  });

  test('inconsistent probabilities are rejected', () async {
    final data = responseData();
    (data['prediction'] as Map)['confidence'] = 99.0;
    final cubit = ScanCubit(
        scanRepository: repository(() =>
            MockClient((_) async => http.Response(jsonEncode(data), 200))));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.failure);
    await cubit.close();
  });

  test('timeout covers stalled response body and closes client', () async {
    final body = StreamController<List<int>>();
    final client =
        StreamClient(() async => http.StreamedResponse(body.stream, 200));
    final cubit = ScanCubit(
        scanRepository: repository(() => client,
            timeout: const Duration(milliseconds: 25)));
    await cubit.analyzeImage(image);
    expect(cubit.state.status, ScanStatus.failure);
    expect(cubit.state.errorMessage, contains('too long'));
    expect(client.closed, isTrue);
    body.add(utf8.encode(jsonEncode(responseData())));
    await body.close();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.status, ScanStatus.failure);
    await cubit.close();
  });

  test('timeout covers discovery and prevents late upload', () async {
    final discovery = Completer<String>();
    var sent = false;
    final client = StreamClient(() async {
      sent = true;
      return http.StreamedResponse(const Stream.empty(), 200);
    });
    final cubit = ScanCubit(
        scanRepository: repository(() => client,
            timeout: const Duration(milliseconds: 25),
            discover: () => discovery.future));
    await cubit.analyzeImage(image);
    discovery.complete('http://localhost/api/v1');
    await Future<void>.delayed(Duration.zero);
    expect(sent, isFalse);
    expect(client.closed, isTrue);
    expect(cubit.state.status, ScanStatus.failure);
    await cubit.close();
  });

  test('retry creates a fresh request and can recover', () async {
    var calls = 0;
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient((_) async {
              calls++;
              return http.Response(
                  calls == 1 ? '{}' : jsonEncode(responseData()),
                  calls == 1 ? 500 : 200);
            })));
    await cubit.analyzeImage(image);
    await cubit.retry();
    expect(calls, 2);
    expect(cubit.state.status, ScanStatus.success);
    await cubit.close();
  });

  test('closing cubit discards late successful response', () async {
    final pending = Completer<http.Response>();
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient((_) => pending.future)));
    final future = cubit.analyzeImage(image);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await cubit.close();
    pending.complete(http.Response(jsonEncode(responseData()), 200));
    await future;
    expect(cubit.state.result, isNull);
  });

  test('double tap does not submit twice', () async {
    var calls = 0;
    final pending = Completer<http.Response>();
    final cubit = ScanCubit(
        scanRepository: repository(() => MockClient((_) {
              calls++;
              return pending.future;
            })));
    final first = cubit.analyzeImage(image);
    final second = cubit.analyzeImage(image);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    pending.complete(http.Response(jsonEncode(responseData()), 200));
    await Future.wait([first, second]);
    expect(calls, 1);
    await cubit.close();
  });
}
