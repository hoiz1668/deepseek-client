import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_service.dart';

/// Фоновая проверка обновлений без стартовой модалки.
///
/// Контроллер хранит доступное обновление для точки на иконке настроек и
/// строки в шторке. Ручная проверка возвращает результат, чтобы экран
/// настроек мог показать диалог или snackbar.
class UpdateController extends ChangeNotifier {
  UpdateController._(this._service, this._prefs, this._dismissedVersion);

  static const String _dismissedKey = 'update_dismissed_version_v1';

  final UpdateService _service;
  final SharedPreferences? _prefs;
  String? _dismissedVersion;

  AppUpdate? _available;
  AppUpdate? get available => _available;
  bool get hasUpdate => _available != null;

  bool _checking = false;
  bool get checking => _checking;

  String? _lastError;
  String? get lastError => _lastError;

  String? get dismissedVersion => _dismissedVersion;

  static Future<UpdateController> load(UpdateService service) async {
    SharedPreferences? prefs;
    try {
      // В тестах/на нестандартной платформе плагин может не ответить:
      // не блокируем старт приложения дольше половины секунды.
      prefs = await SharedPreferences.getInstance().timeout(
        const Duration(milliseconds: 500),
      );
    } catch (_) {
      // Без prefs контроллер всё равно работает в памяти.
    }
    final dismissed = prefs?.getString(_dismissedKey);
    return UpdateController._(service, prefs, dismissed);
  }

  /// Тихая проверка при запуске. Ошибки не показываются пользователю.
  Future<void> checkSilently() async {
    await _run(force: false);
  }

  /// Ручная проверка из настроек. Возвращает результат текущего запроса.
  Future<UpdateCheckResult> checkManually() => _run(force: true);

  Future<UpdateCheckResult> _run({required bool force}) async {
    if (_checking) return const UpdateCheckResult();
    _checking = true;
    notifyListeners();
    try {
      final result = await _service.checkForUpdate(force: force);
      _lastError = result.error;
      final update = result.update;
      if (update != null) {
        _available = update.version == _dismissedVersion ? null : update;
      } else if (!result.failed) {
        _available = null;
      }
      return result;
    } catch (error) {
      // Контроллер не должен ронять UI даже при неожиданной ошибке сервиса.
      _lastError = error.toString();
      return UpdateCheckResult(error: _lastError);
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  /// Пользователь отклонил версию — больше не показываем её в шторке и
  /// настройках до выхода следующего релиза.
  Future<void> dismiss(String version) async {
    _dismissedVersion = version;
    if (_available?.version == version) _available = null;
    notifyListeners();
    try {
      await _prefs?.setString(_dismissedKey, version);
    } catch (_) {
      // Не критично: скрытие останется до перезапуска.
    }
  }
}
