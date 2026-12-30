class AppConfig {
  AppConfig._();

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://zhpayihqgbpxlxlkxrfy.supabase.co',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_oeg6U-7bYuSdB0U21bbF-A_DJTpeUA3',
  );

  /// Public AI forwarding number assigned to the service (never store secrets here)
  static const String defaultAiNumber = '+917965865618';

  /// Deferred for later: enable with --dart-define=ENABLE_GOOGLE_SIGN_IN=true
  static const bool enableGoogleSignIn = bool.fromEnvironment(
    'ENABLE_GOOGLE_SIGN_IN',
    defaultValue: false,
  );

  /// Pass via: --dart-define=GOOGLE_WEB_CLIENT_ID="xxx.apps.googleusercontent.com"
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static const String oauthRedirectUrl =
      'io.supabase.telugucallassistant://login-callback/';
}
