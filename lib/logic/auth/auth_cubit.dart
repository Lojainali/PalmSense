import 'dart:async';
import 'dart:io';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/user_model.dart';
import '../../data/models/scan_model.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/avatar_store.dart';
import '../../data/repositories/scan_repository.dart';
import '../../core/constants/api_constants.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final AuthRepository _authRepository;
  final ScanRepository _scanRepository;
  final AvatarStore _avatarStore;
  int _sessionGeneration = 0;
  int _historyRequest = 0;
  static final RegExp _emailRegExp = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );

  AuthCubit(
      {AuthRepository? authRepository,
      ScanRepository? scanRepository,
      AvatarStore? avatarStore})
      : _authRepository = authRepository ?? AuthRepository(),
        _scanRepository = scanRepository ?? ScanRepository(),
        _avatarStore = avatarStore ?? AvatarStore(),
        super(const AuthState());

  int _beginSessionTransition() {
    _historyRequest++;
    return ++_sessionGeneration;
  }

  bool _currentSession(int generation) =>
      !isClosed && generation == _sessionGeneration;

  static String _normalizeEmail(String email) => email.trim().toLowerCase();

  bool _ownsHistory(int generation, int request, String email) =>
      _currentSession(generation) &&
      request == _historyRequest &&
      state.status == AuthStatus.authenticated &&
      _normalizeEmail(state.user?.email ?? '') == email;

  Future<void> login({required String email, required String password}) async {
    final trimmedEmail = email.trim();
    final trimmedPassword = password.trim();

    if (trimmedEmail.isEmpty || trimmedPassword.isEmpty) {
      emit(state.copyWith(
          status: AuthStatus.failure,
          errorMessage: 'Please fill in all fields'));
      return;
    }

    if (!_emailRegExp.hasMatch(trimmedEmail)) {
      emit(state.copyWith(
          status: AuthStatus.failure,
          errorMessage:
              'Please enter a valid email address (e.g. user@gmail.com)'));
      return;
    }

    final generation = _beginSessionTransition();
    emit(const AuthState(status: AuthStatus.submitting));
    try {
      final account = await _authRepository.signIn(
        email: trimmedEmail,
        password: trimmedPassword,
      );
      if (!_currentSession(generation)) return;
      // Every account request from here on, history included, sends it.
      ApiSession.token = account.token;
      final userDoc = account.user;

      List<ScanModel> history = const [];
      var historyStatus = ScanHistoryStatus.ready;
      try {
        history =
            await _scanRepository.fetchScanHistory(userEmail: trimmedEmail);
      } catch (_) {
        historyStatus = ScanHistoryStatus.failure;
      }
      if (!_currentSession(generation)) return;

      // This account's own saved picture, never another account's.
      final savedAvatar = await _avatarStore
          .pathFor((userDoc['email'] as String?) ?? trimmedEmail);
      if (!_currentSession(generation)) return;

      final user = UserModel(
        fullName: (userDoc['fullName'] as String?) ?? 'PalmSense User',
        email: (userDoc['email'] as String?) ?? trimmedEmail,
        farmName: (userDoc['farmName'] as String?) ?? 'Main Grove',
        location: (userDoc['location'] as String?) ?? 'Egypt',
        totalScans: history.length,
        diseasesFound: history.where((s) => s.isDiseaseResult).length,
        farmBlocks: (userDoc['farmBlocks'] as int?) ?? 1,
        totalPalmCount: (userDoc['totalPalmCount'] as num?)?.toInt(),
        avatarPath: savedAvatar,
      );
      emit(AuthState(
        status: AuthStatus.authenticated,
        user: user,
        scanHistory: List<ScanModel>.unmodifiable(history),
        scanHistoryStatus: historyStatus,
      ));
      unawaited(DeviceSessionService.saveSession(
        email: user.email,
        fullName: user.fullName,
        token: account.token,
      ));
    } catch (e) {
      if (!_currentSession(generation)) return;
      emit(state.copyWith(
          status: AuthStatus.failure, errorMessage: _cleanAuthError(e)));
    }
  }

  Future<void> signUp({
    required String fullName,
    required String email,
    required String password,
    required String confirmPassword,
    required String farmName,
    required String location,
    int farmBlocks = 1,
    int totalPalmCount = 0,
  }) async {
    final trimmedName = fullName.trim();
    final trimmedEmail = email.trim();
    final trimmedPassword = password.trim();
    final trimmedFarm = farmName.trim();
    final trimmedLocation = location.trim();

    if (trimmedName.isEmpty ||
        trimmedEmail.isEmpty ||
        trimmedPassword.isEmpty ||
        trimmedFarm.isEmpty ||
        trimmedLocation.isEmpty) {
      emit(state.copyWith(
          status: AuthStatus.failure,
          errorMessage: 'Please fill in all required fields'));
      return;
    }

    if (!_emailRegExp.hasMatch(trimmedEmail)) {
      emit(state.copyWith(
          status: AuthStatus.failure,
          errorMessage: 'Please enter a valid email address'));
      return;
    }

    if (trimmedPassword != confirmPassword) {
      emit(state.copyWith(
          status: AuthStatus.failure, errorMessage: 'Passwords do not match'));
      return;
    }

    final generation = _beginSessionTransition();
    emit(const AuthState(status: AuthStatus.submitting));
    try {
      final account = await _authRepository.signUp(
        email: trimmedEmail,
        password: trimmedPassword,
        fullName: trimmedName,
        farmName: trimmedFarm,
        location: trimmedLocation,
        farmBlocks: farmBlocks,
        totalPalmCount: totalPalmCount,
      );
      if (!_currentSession(generation)) return;
      ApiSession.token = account.token;
      final newUser = UserModel(
        fullName: trimmedName,
        email: trimmedEmail,
        farmName: trimmedFarm,
        location: trimmedLocation,
        totalScans: 0,
        diseasesFound: 0,
        farmBlocks: farmBlocks,
        totalPalmCount: totalPalmCount,
      );
      emit(AuthState(
        status: AuthStatus.authenticated,
        user: newUser,
        scanHistoryStatus: ScanHistoryStatus.ready,
      ));
      unawaited(DeviceSessionService.saveSession(
        email: newUser.email,
        fullName: newUser.fullName,
        token: account.token,
      ));
    } catch (e) {
      if (!_currentSession(generation)) return;
      emit(state.copyWith(
          status: AuthStatus.failure, errorMessage: _cleanAuthError(e)));
    }
  }

  /// Saves on the server first and changes local values only after it
  /// confirms; returns false when nothing was saved. Null fields stay as they
  /// are. The account email is fixed: the server has no rename API, so
  /// changing it here would orphan saved scans and the device session.
  Future<bool> updateProfile({
    String? fullName,
    String? farmName,
    String? location,
    int? farmBlocks,
    int? totalPalmCount,
  }) async {
    final current = state.user;
    if (current == null) return false;
    final generation = _sessionGeneration;

    try {
      await _authRepository.updateProfile(
        email: current.email,
        fullName: fullName,
        farmName: farmName,
        location: location,
        farmBlocks: farmBlocks,
        totalPalmCount: totalPalmCount,
      );
    } catch (_) {
      return false;
    }
    // A save that finishes after sign-out or an account switch is not applied.
    final latest = state.user;
    if (!_currentSession(generation) || latest == null) return false;
    emit(state.copyWith(
      user: latest.copyWith(
        fullName: fullName,
        farmName: farmName,
        location: location,
        farmBlocks: farmBlocks,
        totalPalmCount: totalPalmCount,
      ),
    ));
    return true;
  }

  /// Reload saved rows after prediction; a result alone is not saved history.
  void recordScan({required String userEmail}) {
    if (isClosed ||
        state.status != AuthStatus.authenticated ||
        _normalizeEmail(userEmail).isEmpty ||
        _normalizeEmail(state.user?.email ?? '') !=
            _normalizeEmail(userEmail)) {
      return;
    }
    unawaited(refreshScanStats());
  }

  /// Shares one account's saved rows and counters across Home and History.
  Future<void> refreshScanStats() async {
    final current = state.user;
    if (isClosed ||
        current == null ||
        state.status != AuthStatus.authenticated) {
      return;
    }
    final email = _normalizeEmail(current.email);
    if (email.isEmpty) return;
    final generation = _sessionGeneration;
    final request = ++_historyRequest;
    emit(state.copyWith(scanHistoryStatus: ScanHistoryStatus.loading));
    try {
      final history = await _scanRepository.fetchScanHistory(userEmail: email);
      if (!_ownsHistory(generation, request, email)) return;
      // Preserve profile edits made while this request was in flight.
      final latestUser = state.user!;
      emit(state.copyWith(
        user: latestUser.copyWith(
          totalScans: history.length,
          diseasesFound: history.where((s) => s.isDiseaseResult).length,
        ),
        scanHistory: List<ScanModel>.unmodifiable(history),
        scanHistoryStatus: ScanHistoryStatus.ready,
      ));
    } catch (_) {
      if (!_ownsHistory(generation, request, email)) return;
      emit(state.copyWith(scanHistoryStatus: ScanHistoryStatus.failure));
    }
  }

  /// Clears all saved scan records for the signed-in account on the server
  /// and resets local scan history and counters.
  Future<bool> clearScanHistory() async {
    final current = state.user;
    if (isClosed ||
        current == null ||
        state.status != AuthStatus.authenticated) {
      return false;
    }
    final email = _normalizeEmail(current.email);
    if (email.isEmpty) return false;
    final generation = _sessionGeneration;
    final request = ++_historyRequest;
    final cleared = await _scanRepository.clearScanHistory(
      userEmail: email,
      scanIds: state.scanHistory.map((s) => s.id),
    );
    if (!cleared || !_ownsHistory(generation, request, email)) {
      return false;
    }
    final latestUser = state.user!;
    emit(state.copyWith(
      user: latestUser.copyWith(
        totalScans: 0,
        diseasesFound: 0,
      ),
      scanHistory: const [],
      scanHistoryStatus: ScanHistoryStatus.ready,
    ));
    return true;
  }

  /// Restores a previously authenticated user session (used by SplashScreen).
  Future<void> restoreSession(UserModel user,
      {List<ScanModel>? scanHistory}) async {
    final generation = _beginSessionTransition();
    emit(const AuthState());
    // This account's own saved picture, never another account's.
    final savedAvatar = await _avatarStore.pathFor(user.email);
    if (!_currentSession(generation)) return;
    final restoredUser = user.copyWith(
        avatarPath: savedAvatar, clearAvatar: savedAvatar == null);
    emit(AuthState(
      status: AuthStatus.authenticated,
      user: scanHistory == null
          ? restoredUser
          : restoredUser.copyWith(
              totalScans: scanHistory.length,
              diseasesFound:
                  scanHistory.where((s) => s.isDiseaseResult).length,
            ),
      scanHistory: List<ScanModel>.unmodifiable(scanHistory ?? const []),
      scanHistoryStatus: scanHistory == null
          ? ScanHistoryStatus.initial
          : ScanHistoryStatus.ready,
    ));
  }

  /// Keeps a private copy of [picked] as this account's picture; returns
  /// false when it could not be saved.
  Future<bool> saveAvatar(File picked) async {
    final current = state.user;
    if (current == null) return false;
    final generation = _sessionGeneration;
    final saved = await _avatarStore.save(current.email, picked);
    final latest = state.user;
    if (saved == null || !_currentSession(generation) || latest == null) {
      return false;
    }
    emit(state.copyWith(user: latest.copyWith(avatarPath: saved)));
    return true;
  }

  /// Forgets the session on this phone at once, then asks the server to end
  /// it too; a later sign-in is never undone by this one.
  Future<void> signOut() async {
    _beginSessionTransition();
    emit(const AuthState());
    final token = ApiSession.token;
    ApiSession.token = null;
    await DeviceSessionService.clearSession();
    await _authRepository.signOut(token: token);
  }

  /// Deletes the account on the server first. Only after it confirms does the
  /// app sign out and remove local data; otherwise it returns false and the
  /// user stays signed in.
  Future<bool> deleteAccount() async {
    final current = state.user;
    if (current == null) return false;
    final generation = _sessionGeneration;
    try {
      await _authRepository.deleteAccount(email: current.email);
    } catch (_) {
      return false;
    }
    await _avatarStore.delete(current.email);
    // Signed out or switched account while waiting: leave that state alone.
    if (!_currentSession(generation)) return true;
    _beginSessionTransition();
    emit(const AuthState());
    // The server has ended every session of the deleted account.
    ApiSession.token = null;
    await DeviceSessionService.clearSession();
    return true;
  }

  static String _cleanAuthError(dynamic e) {
    final msg = e.toString().replaceAll('Exception: ', '').trim();
    if (msg.contains('Server connection error')) {
      // A cloud server that slept for a while needs about a minute to wake.
      return 'Cannot reach the PalmSense server. Check your connection and try again in a minute.';
    }
    return msg;
  }
}
