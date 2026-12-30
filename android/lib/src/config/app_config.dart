class AppConfig {
  const AppConfig._();

  static const String appVersion = '1.1.3';
  static const String githubRepo = 'hisensetelevizor647-art/browsercool';
  static const String githubReleasesApiUrl =
      'https://api.github.com/repos/hisensetelevizor647-art/browsercool/releases?per_page=10';

  static const String _definedGeminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
  );

  static const String _definedOpenRouterApiKey = String.fromEnvironment(
    'OPENROUTER_API_KEY',
  );

  static const String _definedGeminiBaseUrl = String.fromEnvironment(
    'GEMINI_BASE_URL',
    defaultValue: 'https://generativelanguage.googleapis.com/v1beta',
  );

  static const String _definedOpenRouterBaseUrl = String.fromEnvironment(
    'OPENROUTER_BASE_URL',
    defaultValue: 'https://openrouter.ai/api/v1',
  );

  static const String _definedAndroidUpdateUrl = String.fromEnvironment(
    'ANDROID_UPDATE_URL',
    defaultValue: 'https://olewser.netlify.app/#download',
  );

  static const String _definedDirectApkUrl = String.fromEnvironment(
    'ANDROID_APK_URL',
    defaultValue:
        'https://github.com/hisensetelevizor647-art/browsercool/releases/latest/download/Olewser-v1.1.3-github.apk',
  );

  static String get geminiApiKey => _definedGeminiApiKey.trim();

  static String get openRouterApiKey => _definedOpenRouterApiKey.trim();

  static String get geminiBaseUrl => _definedGeminiBaseUrl;

  static String get openRouterBaseUrl => _definedOpenRouterBaseUrl;

  static String get androidUpdateUrl => _definedAndroidUpdateUrl;

  static String get directApkUrl => _definedDirectApkUrl;
}
