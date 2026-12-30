import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';

class AuthService {
  AuthService(this._client);

  final SupabaseClient _client;
  bool _googleInitialized = false;

  User? get currentUser => _client.auth.currentUser;
  Session? get currentSession => _client.auth.currentSession;
  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Returns true if a session was created immediately (auto-confirm enabled),
  /// or false if the user needs to confirm their email before signing in.
  Future<bool> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final cleanName = fullName.trim();
    final res = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: AppConfig.oauthRedirectUrl,
      data: cleanName.isNotEmpty ? {'full_name': cleanName} : null,
    );
    return res.session != null;
  }

  Future<void> resendSignupConfirmation(String email) async {
    await _client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: AppConfig.oauthRedirectUrl,
    );
  }

  Future<void> sendPasswordReset(String email) async {
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: AppConfig.oauthRedirectUrl,
    );
  }

  Future<void> signInWithGoogle() async {
    final configuredWebId = AppConfig.googleWebClientId.trim();
    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          serverClientId: configuredWebId.isNotEmpty ? configuredWebId : null,
        );
        _googleInitialized = true;
      }

      if (GoogleSignIn.instance.supportsAuthenticate()) {
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken != null && idToken.isNotEmpty) {
          await _client.auth.signInWithIdToken(
            provider: OAuthProvider.google,
            idToken: idToken,
          );
          return;
        }
      }
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthException('Google sign-in was cancelled.');
      }
      // Fall through to Supabase browser OAuth if native Credential Manager needs Web Client ID
    } catch (_) {
      // Fall through to Supabase browser OAuth
    }

    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.oauthRedirectUrl,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

  Future<void> acceptDpdpConsent() async {
    await _client.functions.invoke(
      'setup-assistant',
      body: {'action': 'mark_consent'},
    );
  }

  Future<void> signOut({String? activeFcmToken}) async {
    if (activeFcmToken != null && activeFcmToken.isNotEmpty) {
      try {
        await _client.functions.invoke(
          'register-device',
          body: {'fcm_token': activeFcmToken, 'deactivate': true},
        );
      } catch (_) {}
    }

    try {
      if (_googleInitialized) {
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {}

    await _client.auth.signOut();
  }

  Future<void> deleteAccount() async {
    final res = await _client.functions.invoke('delete-account', body: {});
    if (res.status >= 400) {
      throw Exception(res.data?['error'] ?? 'Failed to delete account');
    }
    try {
      if (_googleInitialized) {
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {}
    await _client.auth.signOut();
  }
}
