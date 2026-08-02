class AppConfig {
  static const String apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://CHANGE-ME.onrender.com',
  );

  static String get normalizedApiUrl =>
      apiUrl.trim().replaceAll(RegExp(r'/+$'), '');

  static bool get isConfigured {
    final value = normalizedApiUrl;
    if (value.contains('CHANGE-ME')) return false;
    return value.startsWith('https://') ||
        value.startsWith('http://10.0.2.2') ||
        value.startsWith('http://127.0.0.1') ||
        value.startsWith('http://localhost') ||
        value.startsWith('http://192.168.') ||
        value.startsWith('http://10.');
  }
}
