import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:zcanopy/config/google_config.dart';

/// Thrown when the user dismisses the Google account chooser. UI should treat
/// this as a no-op rather than an error.
class GoogleAuthCanceledException implements Exception {
  GoogleAuthCanceledException();
}

/// The subset of a Google account the customer backend needs.
class GoogleAccount {
  GoogleAccount({
    required this.id,
    required this.email,
    required this.displayName,
    this.photoUrl,
    this.idToken,
  });

  /// Stable Google account identifier (maps to the ID-token `sub`). This is the
  /// value the backend persists as `googleId` and matches on future sign-ins.
  final String id;
  final String email;
  final String displayName;
  final String? photoUrl;

  /// OpenID Connect ID token, present when `serverClientId` is configured. The
  /// current customer endpoint trusts `id`, so this is kept for forward
  /// compatibility if the gateway later verifies it.
  final String? idToken;

  String? get firstName {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? null : parts.first;
  }

  String? get lastName {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.length <= 1) return null;
    return parts.sublist(1).join(' ');
  }
}

/// Thin wrapper around `google_sign_in` (v7 API) so the rest of the app never
/// touches the plugin directly and cancellation is normalised.
class GoogleAuthService {
  GoogleAuthService._();

  static final GoogleAuthService instance = GoogleAuthService._();

  final GoogleSignIn _google = GoogleSignIn.instance;
  bool _initialized = false;

  static String _redact(String? token) {
    if (token == null) return '<null>';
    if (token.length <= 16) return '<$token.length chars>';
    return '${token.substring(0, 8)}...${token.substring(token.length - 8)} (${token.length} chars)';
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (kDebugMode) {
      debugPrint(
        '[GoogleAuth] initialize(serverClientId: ${GoogleConfig.serverClientId})',
      );
    }
    try {
      await _google.initialize(serverClientId: GoogleConfig.serverClientId);
      if (kDebugMode) debugPrint('[GoogleAuth] initialize: OK');
    } catch (e) {
      // `initialize` can throw if it has already run; the instance is still
      // usable, so log in debug and continue rather than blocking sign-in.
      if (kDebugMode) debugPrint('[GoogleAuth] initialize: $e (continuing)');
    }
    _initialized = true;
  }

  /// Runs the interactive Google sign-in flow and returns the selected account.
  /// Throws [GoogleAuthCanceledException] if the user backs out.
  Future<GoogleAccount> signIn() async {
    await _ensureInitialized();
    if (kDebugMode) {
      debugPrint('[GoogleAuth] authenticate(): opening account picker...');
    }
    try {
      final account = await _google.authenticate();
      if (kDebugMode) {
        debugPrint('[GoogleAuth] authenticate(): account selected');
        debugPrint('[GoogleAuth]  id (sub): ${account.id}');
        debugPrint('[GoogleAuth]  email: ${account.email}');
        debugPrint(
          '[GoogleAuth]  displayName: ${account.displayName?.trim()}',
        );
        debugPrint('[GoogleAuth]  photoUrl: ${account.photoUrl}');
        debugPrint(
          '[GoogleAuth]  idToken: ${_redact(account.authentication.idToken)}',
        );
        if (account.authentication.idToken == null) {
          debugPrint(
            '[GoogleAuth]  WARNING: no ID token - check serverClientId + SHA-1/SHA-256 '
            'fingerprints in Google Cloud console',
          );
        }
      }
      return GoogleAccount(
        id: account.id,
        email: account.email,
        displayName: account.displayName?.trim() ?? '',
        photoUrl: account.photoUrl,
        idToken: account.authentication.idToken,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        if (kDebugMode) debugPrint('[GoogleAuth] authenticate(): user canceled');
        throw GoogleAuthCanceledException();
      }
      if (kDebugMode) {
        debugPrint(
          '[GoogleAuth] authenticate(): FAILED code=${e.code} '
          'description=${e.description}',
        );
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    if (kDebugMode) debugPrint('[GoogleAuth] signOut(): clearing session');
    try {
      await _google.signOut();
      if (kDebugMode) debugPrint('[GoogleAuth] signOut(): OK');
    } catch (e) {
      if (kDebugMode) debugPrint('[GoogleAuth] signOut(): $e');
    }
  }
}
