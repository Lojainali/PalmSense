import 'package:equatable/equatable.dart';
import '../../data/models/user_model.dart';
import '../../data/models/scan_model.dart';

enum AuthStatus { unauthenticated, submitting, authenticated, failure }

enum ScanHistoryStatus { initial, loading, ready, failure }

class AuthState extends Equatable {
  final AuthStatus status;
  final UserModel? user;
  final String? errorMessage;
  final List<ScanModel> scanHistory;
  final ScanHistoryStatus scanHistoryStatus;

  const AuthState({
    this.status = AuthStatus.unauthenticated,
    this.user,
    this.errorMessage,
    this.scanHistory = const [],
    this.scanHistoryStatus = ScanHistoryStatus.initial,
  });

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    String? errorMessage,
    List<ScanModel>? scanHistory,
    ScanHistoryStatus? scanHistoryStatus,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      errorMessage: errorMessage,
      scanHistory: scanHistory ?? this.scanHistory,
      scanHistoryStatus: scanHistoryStatus ?? this.scanHistoryStatus,
    );
  }

  /// Auth screens react to sign-in transitions and new errors only; history
  /// refreshes keep the status authenticated and must not navigate again.
  static bool authScreenShouldListen(AuthState previous, AuthState current) =>
      (current.status == AuthStatus.authenticated &&
          previous.status != AuthStatus.authenticated) ||
      (current.status == AuthStatus.failure &&
          (previous.status != AuthStatus.failure ||
              previous.errorMessage != current.errorMessage));

  @override
  List<Object?> get props =>
      [status, user, errorMessage, scanHistory, scanHistoryStatus];
}
