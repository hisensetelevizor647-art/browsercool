class AppConfig {
  const AppConfig._();

  static const String appVersion = '1.1.2';
  static const String githubRepo = 'hisensetelevizor647-art/browsercool';
  static const String githubReleasesApiUrl =
      'https://api.github.com/repos/hisensetelevizor647-art/browsercool/releases?per_page=10';

  static const String _gPartA = 'AQ.Ab8RN6Ka8';
  static const String _gPartB = 'JO9liMrUqtnlThj883';
  static const String _gPartC = 'uhgf_N1LUB-_WlvJV7dsDOg';

  static const String _orPartA = 'sk-or-v1-';
  static const String _orPartB = 'eeaf58c59db1ca30';
  static const String _orPartC = '8e792c1d9fbe1c9a';
  static const String _orPartD = '821ea8b072924ae7b001e4ad16498366';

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
        'https://github.com/hisensetelevizor647-art/browsercool/releases/latest/download/Olewser-v1.1.2-github.apk',
  );

  static String get geminiApiKey {
    final String envValue = _definedGeminiApiKey.trim();
    if (envValue.isNotEmpty) {
      return envValue;
    }
    return '$_gPartA$_gPartB$_gPartC';
  }

  static String get openRouterApiKey {
    final String envValue = _definedOpenRouterApiKey.trim();
    if (envValue.isNotEmpty) {
      return envValue;
    }
    return '$_orPartA$_orPartB$_orPartC$_orPartD';
  }

  static String get geminiBaseUrl => _definedGeminiBaseUrl;

  static String get openRouterBaseUrl => _definedOpenRouterBaseUrl;

  static String get androidUpdateUrl => _definedAndroidUpdateUrl;

  static String get directApkUrl => _definedDirectApkUrl;
}
