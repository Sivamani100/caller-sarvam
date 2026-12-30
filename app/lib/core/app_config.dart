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

  /// Google Sign-In enabled; Android Client ID comes from google-services.json (SHA-1 bound)
  static const bool enableGoogleSignIn = bool.fromEnvironment(
    'ENABLE_GOOGLE_SIGN_IN',
    defaultValue: true,
  );

  /// Android OAuth 2.0 Client ID (generated for com.caller.ai.telugu_call_assistant + debug SHA-1)
  static const String googleAndroidClientId =
      '319168389239-dbeopcc2df4tj5d2f7i04slm8hplokru.apps.googleusercontent.com';

  /// Optional override for Web Client ID (`client_type: 3`); when blank, google_sign_in
  /// auto-reads `default_web_client_id` from google-services.json if present.
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static const String oauthRedirectUrl =
      'io.supabase.telugucallassistant://login-callback/';
}
