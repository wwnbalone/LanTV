import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/app_settings.dart';

/// Persists [AppSettings] in SharedPreferences.
class SettingsRepository {
  SettingsRepository(this._prefs);

  static const _settingsKey = 'lantv_app_settings_v1';

  final SharedPreferences _prefs;

  AppSettings load() {
    final raw = _prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(raw);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    await _prefs.setString(_settingsKey, settings.toJson());
  }
}
