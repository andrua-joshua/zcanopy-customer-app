import 'package:hive/hive.dart';

/// Google OAuth configuration for customer sign-in.
///
/// [serverClientId] is the **Web** OAuth client id (the `client_type: 3` entry
/// in `android/app/google-services.json`). `google_sign_in` uses it to mint an
/// ID token whose audience matches, and it is project-level, so it stays valid
/// across app package changes within the same Firebase project.
///
/// If you re-run `flutterfire configure` against a different Firebase project,
/// update this value (or store a `googleServerClientId` override in `myStore`).
class GoogleConfig {
  GoogleConfig._();

  static const String kDefaultServerClientId =
      '361663672020-hcne0osolr1iusi02sce2tkhocdar7hm.apps.googleusercontent.com';

  static String get serverClientId {
    try {
      final override = Hive.box('myStore')
          .get('googleServerClientId')
          ?.toString();
      if (override != null && override.isNotEmpty) return override;
    } catch (_) {}
    return kDefaultServerClientId;
  }
}
