import 'package:equatable/equatable.dart';
import '../../data/models/scan_model.dart';

enum ScanStatus { idle, analyzing, success, failure }

class ScanState extends Equatable {
  final ScanStatus status;
  final ScanModel? result;
  final String? errorMessage;

  const ScanState(
      {this.status = ScanStatus.idle, this.result, this.errorMessage});

  ScanState copyWith(
      {ScanStatus? status, ScanModel? result, String? errorMessage}) {
    return ScanState(
        status: status ?? this.status,
        result: result,
        errorMessage: errorMessage);
  }

  @override
  List<Object?> get props => [status, result, errorMessage];
}
