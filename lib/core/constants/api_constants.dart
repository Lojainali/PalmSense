import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';
import 'dart:io';

/// Central API Configuration for PalmSense.
///
/// Features ZERO-CONFIG Dynamic Network Auto-Discovery:
/// Automatically detects and connects to the active AI backend server across:
/// 1. Loopback / ADB reverse (`127.0.0.1:8000`)
/// 2. Android Emulator virtual router (`10.0.2.2:8000`)
/// 3. Ultra-fast UDP broadcast discovery on ANY Wi-Fi or mobile hotspot (port 8888)
/// 4. Dynamic subnet probing (automatically detects current Wi-Fi IP and tests subnet)
///
/// Works on any Wi-Fi network without changing code or manual IP entry.
class ApiConstants {
  ApiConstants._();

  // Active detected base URL (defaults to localhost loopback)
  static String _activeBaseUrl = const String.fromEnvironment(
    'PALMSENSE_API_URL',
    defaultValue: 'http://127.0.0.1:8000/api/v1',
  );

  /// Currently active backend base URL
  static String get backendBaseUrl => _activeBaseUrl;

  /// How long to wait for a reply that takes up to [seconds] from a server on
  /// the local network. A cloud server (https) may first have to start, which
  /// adds a few seconds, so it gets 15 seconds more.
  static Duration wait(int seconds) => Duration(
      seconds: _activeBaseUrl.startsWith('https://') ? seconds + 15 : seconds);

  static Future<String>? _discovery;

  static Future<bool> _probe(String root, Duration timeout) async {
    final client = http.Client();
    try {
      final response =
          await client.get(Uri.parse('$root/health')).timeout(timeout);
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      return data is Map &&
          data['service_id'] == 'palmsense-graduation-update' &&
          data['api_version'] == '3.0.0' &&
          data['model_ready'] == true;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  /// Manually override the backend URL if ever needed
  static void setServerUrl(String url) {
    var cleaned = url.trim();
    if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
      cleaned = 'http://$cleaned';
    }
    if (!cleaned.endsWith('/api/v1')) {
      if (cleaned.endsWith('/')) {
        cleaned = '${cleaned}api/v1';
      } else {
        cleaned = '$cleaned/api/v1';
      }
    }
    _activeBaseUrl = cleaned;
  }

  /// Automatically discovers and binds to the active backend server URL.
  /// Runs silently in the background across all networks without hardcoded IPs.
  static Future<String> autoDetectServer() {
    return _discovery ??= _detectServer().whenComplete(() => _discovery = null);
  }

  static Future<String> _detectServer() async {
    // A cloud address (https) is fixed when the app is built: a server found
    // on the local network, such as a development PC, must never replace it.
    if (_activeBaseUrl.startsWith('https://')) return _activeBaseUrl;
    try {
      // 1. Quick check if current _activeBaseUrl or localhost works (takes < 400ms)
      try {
        final root = _activeBaseUrl.replaceAll('/api/v1', '');
        if (await _probe(root, const Duration(seconds: 2))) {
          return _activeBaseUrl;
        }
      } catch (_) {}

      // 2. Check 127.0.0.1 (ADB reverse) and 10.0.2.2 (Emulator)
      for (final quickUrl in [
        'http://127.0.0.1:8000',
        'http://10.0.2.2:8000'
      ]) {
        try {
          if (await _probe(quickUrl, const Duration(milliseconds: 500))) {
            _activeBaseUrl = '$quickUrl/api/v1';
            return _activeBaseUrl;
          }
        } catch (_) {}
      }

      // 3. Ultra-fast UDP broadcast discovery (finds PC on any Wi-Fi in ~50ms)
      final udpDiscovered = await _discoverViaUdp();
      if (udpDiscovered != null &&
          await _probe(udpDiscovered.replaceAll('/api/v1', ''),
              const Duration(seconds: 2))) {
        _activeBaseUrl = udpDiscovered;
        return _activeBaseUrl;
      }

      // 4. Dynamic subnet probe (scans current Wi-Fi subnet without hardcoding)
      final subnetDiscovered = await _discoverViaSubnet();
      if (subnetDiscovered != null) {
        _activeBaseUrl = subnetDiscovered;
        return _activeBaseUrl;
      }
    } catch (_) {}

    return _activeBaseUrl;
  }

  /// Broadcasts UDP beacon on port 8888. Laptop responds with its actual IP.
  static Future<String?> _discoverViaUdp() async {
    RawDatagramSocket? socket;
    try {
      final completer = Completer<String?>();
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg != null) {
            final msg = utf8.decode(dg.data).trim();
            if (msg.startsWith('PALMSENSE_SERVER:') && !completer.isCompleted) {
              final url = msg.substring('PALMSENSE_SERVER:'.length).trim();
              completer.complete(url);
            }
          }
        }
      });

      final pingBytes = utf8.encode('PALMSENSE_DISCOVER');
      socket.send(pingBytes, InternetAddress('255.255.255.255'), 8888);

      // Also broadcast to current subnet if detectable
      try {
        final interfaces =
            await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            if (!addr.isLoopback && addr.address.contains('.')) {
              final parts = addr.address.split('.');
              if (parts.length == 4) {
                final bcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
                socket.send(pingBytes, InternetAddress(bcast), 8888);
              }
            }
          }
        }
      } catch (_) {}

      // Wait up to 1.2s for response
      Timer(const Duration(milliseconds: 1200), () {
        if (!completer.isCompleted) completer.complete(null);
      });

      return await completer.future;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  /// Automatically derives the active Wi-Fi subnet and probes candidate IPs
  static Future<String?> _discoverViaSubnet() async {
    try {
      final interfaces =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      final prefixes = <String>{};

      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.contains('.')) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}.');
            }
          }
        }
      }

      for (final prefix in prefixes) {
        // Probe router gateway and common host IPs
        final targets = [
          '${prefix}1',
          '${prefix}2',
          '${prefix}3',
          '${prefix}4',
          '${prefix}5',
          '${prefix}6',
          '${prefix}7',
          '${prefix}8',
          '${prefix}9',
          '${prefix}10',
          '${prefix}15',
          '${prefix}20',
          '${prefix}100',
          '${prefix}101',
          '${prefix}102',
          '${prefix}105',
          '${prefix}150',
          '${prefix}200',
        ];

        final futures = targets.map((ip) async {
          try {
            final url = 'http://$ip:8000';
            if (await _probe(url, const Duration(milliseconds: 500))) {
              return '$url/api/v1';
            }
          } catch (_) {}
          return null;
        });

        final results = await Future.wait(futures);
        for (final r in results) {
          if (r != null) return r;
        }
      }
    } catch (_) {}
    return null;
  }

  // Authentication & Account Endpoints
  static String get signUp => '$backendBaseUrl/auth/signup';
  static String get signIn => '$backendBaseUrl/auth/login';
  static String get signOut => '$backendBaseUrl/auth/logout';
  static String get updateProfile => '$backendBaseUrl/users/profile';
  static String get deleteAccount => '$backendBaseUrl/users/account';

  // Scan & Detection Endpoints
  static String get scanHistory => '$backendBaseUrl/scans';
  static String get predictLeaf => '$backendBaseUrl/predict';

  // Weather Endpoint (uses backend proxy with live Open-Meteo data). The app
  // keeps no weather provider key of its own.
  static String get weatherEndpoint => '$backendBaseUrl/weather';
}

/// The sign-in token the server gave this device at login or sign-up. Every
/// account request sends it, so knowing an account's email is not enough.
class ApiSession {
  ApiSession._();

  static String? _token;

  static String? get token => _token;

  static set token(String? value) =>
      _token = value == null || value.isEmpty ? null : value;

  /// The Authorization header for account requests; empty when signed out.
  static Map<String, String> get headers =>
      _token == null ? const {} : {'Authorization': 'Bearer $_token'};
}

/// Stores the authenticated user session on the device so the app can
/// skip the login screen on subsequent launches (auto-login). The token is
/// kept in the app's private preferences, not in the Android keystore.
class DeviceSessionService {
  static const _keyEmail = 'session_email';
  static const _keyFullName = 'session_full_name';
  static const _keyToken = 'session_token';

  static Future<void> saveSession({
    required String email,
    required String fullName,
    required String token,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyEmail, email);
    await prefs.setString(_keyFullName, fullName);
    await prefs.setString(_keyToken, token);
  }

  /// The saved account; its 'token' is empty for a session saved before the
  /// server issued sign-in tokens.
  static Future<Map<String, String>?> getSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final email = prefs.getString(_keyEmail);
    final fullName = prefs.getString(_keyFullName);
    if (email == null || email.isEmpty) return null;
    return {
      'email': email,
      'fullName': fullName ?? '',
      'token': prefs.getString(_keyToken) ?? '',
    };
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyEmail);
    await prefs.remove(_keyFullName);
    await prefs.remove(_keyToken);
  }
}
