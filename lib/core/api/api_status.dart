import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Состояние доступности API DeepSeek.
enum ApiHealth {
  /// Ещё не проверяли (или ключ не задан).
  unknown,

  /// API отвечает быстро и без ошибок.
  online,

  /// Сервер жив, но перегружен или отвечает медленно.
  degraded,

  /// API не отвечает, хотя интернет есть.
  offline,

  /// Нет подключения к интернету — виноват не DeepSeek.
  noNetwork,
}

enum ApiStatusReason {
  none,
  healthy,
  slowResponse,
  rateLimited,
  serviceUnavailable,
  serverError,
  timeout,
  connectionLost,
  noInternet,
  invalidKey,
  forbidden,
  paymentRequired,
  unknownError,
}

class ApiStatusSnapshot {
  const ApiStatusSnapshot({
    this.health = ApiHealth.unknown,
    this.reason = ApiStatusReason.none,
    this.latency,
    this.statusCode,
    this.checkedAt,
  });

  final ApiHealth health;
  final ApiStatusReason reason;

  /// Время до первого токена или до ответа на лёгкий probe.
  final Duration? latency;
  final int? statusCode;
  final DateTime? checkedAt;

  bool get isProblem =>
      health == ApiHealth.degraded ||
      health == ApiHealth.offline ||
      health == ApiHealth.noNetwork;

  String get title => switch (health) {
    ApiHealth.online => 'API работает штатно',
    ApiHealth.degraded => 'Серверы DeepSeek перегружены',
    ApiHealth.offline => switch (reason) {
      ApiStatusReason.invalidKey => 'Проблема с API-ключом',
      ApiStatusReason.paymentRequired => 'Недостаточно средств',
      ApiStatusReason.forbidden => 'Доступ к API запрещён',
      _ => 'Нет ответа от API',
    },
    ApiHealth.noNetwork => 'Нет подключения к интернету',
    ApiHealth.unknown => 'Статус API неизвестен',
  };

  String get detail => switch (reason) {
    ApiStatusReason.healthy =>
      latency == null
          ? 'Последний запрос прошёл успешно.'
          : 'Ответ за ${formatLatency(latency!)}.',
    ApiStatusReason.slowResponse =>
      'Серверы DeepSeek перегружены. '
          'Ответ занял ${latency == null ? 'слишком много времени' : formatLatency(latency!)} '
          'и может занять ещё больше.',
    ApiStatusReason.rateLimited =>
      'DeepSeek временно ограничивает частоту запросов. Подождите немного.',
    ApiStatusReason.serviceUnavailable =>
      'Серверы DeepSeek перегружены. Ответ может занять больше времени.',
    ApiStatusReason.serverError =>
      'Ошибка на стороне DeepSeek. Попробуйте позже.',
    ApiStatusReason.timeout =>
      'Сервер не ответил вовремя. Проверьте интернет и попробуйте ещё раз.',
    ApiStatusReason.connectionLost =>
      'Нет ответа от API. Проверьте интернет или попробуйте позже.',
    ApiStatusReason.noInternet =>
      'Проверьте Wi-Fi или мобильную сеть. DeepSeek тут ни при чём.',
    ApiStatusReason.invalidKey =>
      'Ключ недействителен. Замените его в настройках.',
    ApiStatusReason.forbidden => 'Проверьте права ключа в аккаунте DeepSeek.',
    ApiStatusReason.paymentRequired =>
      'Пополните баланс на platform.deepseek.com.',
    ApiStatusReason.unknownError => 'API ответил неожиданно. Попробуйте позже.',
    ApiStatusReason.none => 'Проверяем подключение…',
  };

  String get tooltip => '$title\n$detail';

  static String formatLatency(Duration duration) {
    final ms = duration.inMilliseconds;
    if (ms < 1000) return '$ms мс';
    return '${(ms / 1000).toStringAsFixed(1)} с';
  }
}

/// Пассивно-активный монитор DeepSeek API.
///
/// Пассивный режим — главный: статус обновляется по реальным запросам чата
/// (TTFT и код ответа). Активный режим — редкий GET /models при старте,
/// возврате из фона и раз в несколько минут.
class ApiStatusController extends ChangeNotifier {
  ApiStatusController({
    http.Client Function()? clientFactory,
    Future<bool> Function()? hasNetwork,
    DateTime Function()? clock,
    this.probeUrl = 'https://api.deepseek.com/models',
    this.probeTimeout = const Duration(seconds: 12),
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _hasNetwork = hasNetwork ?? _defaultHasNetwork,
       _clock = clock ?? DateTime.now;

  static const Duration fastThreshold = Duration(seconds: 4);
  static const Duration minProbeInterval = Duration(seconds: 30);
  static const Duration failureBackoff = Duration(seconds: 15);
  static const Duration networkBackoff = Duration(seconds: 10);
  static const Duration startupDelay = Duration(seconds: 2);
  static const Duration failureConfirmationDelay = Duration(milliseconds: 900);

  final String probeUrl;
  final Duration probeTimeout;
  final http.Client Function() _clientFactory;
  final Future<bool> Function() _hasNetwork;
  final DateTime Function() _clock;
  http.Client? _client;

  http.Client _httpClient() => _client ??= _clientFactory();

  ApiStatusSnapshot _snapshot = const ApiStatusSnapshot();
  ApiStatusSnapshot get snapshot => _snapshot;

  String? _apiKey;
  String? get apiKey => _apiKey;

  bool _probing = false;
  DateTime? _lastProbeAt;
  DateTime? _backoffUntil;
  DateTime? _requestStartedAt;
  bool _sawToken = false;

  Timer? _startupTimer;
  Timer? _failureTimer;
  bool _disposed = false;

  bool get isProbing => _probing;

  /// Запускает мониторинг. Первый активный probe отложен, чтобы радиомодуль
  /// успел проснуться и точка не мигнула красным при старте приложения.
  void start({required String? apiKey}) {
    _apiKey = apiKey;
    _startupTimer?.cancel();
    if (apiKey == null || apiKey.isEmpty) {
      _publish(ApiHealth.unknown, ApiStatusReason.none);
      return;
    }
    _startupTimer = Timer(startupDelay, () {
      unawaited(probe(force: true));
    });
  }

  /// Меняет ключ и сразу перепроверяет API (например, после настроек).
  void updateApiKey(String? apiKey) {
    _apiKey = apiKey;
    _startupTimer?.cancel();
    if (apiKey == null || apiKey.isEmpty) {
      _publish(ApiHealth.unknown, ApiStatusReason.none);
      return;
    }
    unawaited(probe(force: true));
  }

  /// Редкий активный probe с защитой от лишних запросов.
  Future<void> probe({String? apiKey, bool force = false}) async {
    final key = apiKey ?? _apiKey;
    if (key == null || key.isEmpty) return;

    final now = _clock();
    if (_probing) return;
    if (!force && _lastProbeAt != null) {
      if (now.difference(_lastProbeAt!) < minProbeInterval) return;
    }
    if (!force && _backoffUntil != null && now.isBefore(_backoffUntil!)) {
      return;
    }

    _probing = true;
    _lastProbeAt = now;
    final started = _clock();
    try {
      if (!await _checkNetwork()) {
        _publishNoNetwork();
        return;
      }

      final response = await _httpClient()
          .get(Uri.parse(probeUrl), headers: {'Authorization': 'Bearer $key'})
          .timeout(probeTimeout);
      final latency = _clock().difference(started);
      _applyHttpStatus(response.statusCode, latency: latency);
    } on TimeoutException {
      if (!await _checkNetwork()) {
        _publishNoNetwork();
      } else {
        _publish(ApiHealth.offline, ApiStatusReason.timeout);
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('DeepSeek status probe failed: $error');
      }
      if (!await _checkNetwork()) {
        _publishNoNetwork();
      } else {
        _publish(ApiHealth.offline, ApiStatusReason.connectionLost);
      }
    } finally {
      _probing = false;
    }
  }

  /// Возврат из фона: проверяем, но не чаще, чем раз в 30 секунд.
  Future<void> probeIfStale() => probe();

  // ------------------------------------------------------- пассивный режим

  /// Вызывается прямо перед отправкой запроса в чат.
  void beginRequest() {
    _failureTimer?.cancel();
    _requestStartedAt = _clock();
    _sawToken = false;
  }

  /// Первый токен пришёл — это и есть TTFT.
  void firstToken() {
    if (_sawToken) return;
    _sawToken = true;
    _failureTimer?.cancel();
    final started = _requestStartedAt;
    final latency = started == null ? null : _clock().difference(started);
    _applyHttpStatus(200, latency: latency);
  }

  /// Запрос завершился успешно, но первый токен мог не отметиться.
  void requestSucceeded() {
    if (_sawToken) return;
    _sawToken = true;
    _failureTimer?.cancel();
    final started = _requestStartedAt;
    final latency = started == null ? null : _clock().difference(started);
    _applyHttpStatus(200, latency: latency);
  }

  /// Ошибка запроса. Публикуем с небольшой задержкой: ChatController умеет
  /// повторять транспортные сбои, и мигать красным на 700 мс не нужно.
  void requestFailed({
    int? statusCode,
    Object? error,
    bool isTimeout = false,
    bool isNetwork = false,
  }) {
    if (kDebugMode && error != null) {
      debugPrint('DeepSeek chat failure for status: $error');
    }
    _failureTimer?.cancel();
    _failureTimer = Timer(failureConfirmationDelay, () {
      unawaited(
        _applyFailure(
          statusCode: statusCode,
          isTimeout: isTimeout,
          isNetwork: isNetwork,
        ),
      );
    });
  }

  Future<void> _applyFailure({
    int? statusCode,
    bool isTimeout = false,
    bool isNetwork = false,
  }) async {
    if (statusCode != null) {
      _applyHttpStatus(statusCode);
      return;
    }

    final connected = await _checkNetwork();
    if (!connected) {
      _publishNoNetwork();
      return;
    }

    if (isTimeout) {
      _publish(ApiHealth.offline, ApiStatusReason.timeout);
    } else {
      // SocketException и прочие транспортные сбои.
      _publish(
        ApiHealth.offline,
        isNetwork
            ? ApiStatusReason.connectionLost
            : ApiStatusReason.unknownError,
      );
    }
  }

  void _applyHttpStatus(int statusCode, {Duration? latency}) {
    if (statusCode == 200) {
      final slow = latency != null && latency > fastThreshold;
      _publish(
        slow ? ApiHealth.degraded : ApiHealth.online,
        slow ? ApiStatusReason.slowResponse : ApiStatusReason.healthy,
        latency: latency,
        statusCode: statusCode,
      );
      return;
    }

    final (health, reason) = switch (statusCode) {
      401 => (ApiHealth.offline, ApiStatusReason.invalidKey),
      402 => (ApiHealth.offline, ApiStatusReason.paymentRequired),
      403 => (ApiHealth.offline, ApiStatusReason.forbidden),
      429 => (ApiHealth.degraded, ApiStatusReason.rateLimited),
      503 => (ApiHealth.degraded, ApiStatusReason.serviceUnavailable),
      500 || 502 || 504 => (ApiHealth.offline, ApiStatusReason.serverError),
      >= 500 => (ApiHealth.offline, ApiStatusReason.serverError),
      _ => (ApiHealth.offline, ApiStatusReason.unknownError),
    };
    _publish(health, reason, latency: latency, statusCode: statusCode);
  }

  void _publishNoNetwork() {
    _publish(ApiHealth.noNetwork, ApiStatusReason.noInternet);
  }

  void _publish(
    ApiHealth health,
    ApiStatusReason reason, {
    Duration? latency,
    int? statusCode,
  }) {
    if (_disposed) return;
    final now = _clock();
    _snapshot = ApiStatusSnapshot(
      health: health,
      reason: reason,
      latency: latency,
      statusCode: statusCode,
      checkedAt: now,
    );
    _backoffUntil = switch (health) {
      ApiHealth.online => null,
      ApiHealth.degraded => now.add(failureBackoff),
      ApiHealth.offline => now.add(failureBackoff),
      ApiHealth.noNetwork => now.add(networkBackoff),
      ApiHealth.unknown => null,
    };
    notifyListeners();
  }

  Future<bool> _checkNetwork() async {
    try {
      return await _hasNetwork();
    } catch (_) {
      // Не смогли определить сеть — пусть API-запрос сам покажет ошибку.
      return true;
    }
  }

  static Future<bool> _defaultHasNetwork() async {
    final results = await Connectivity().checkConnectivity();
    return results.any((result) => result != ConnectivityResult.none);
  }

  @override
  void dispose() {
    _disposed = true;
    _startupTimer?.cancel();
    _failureTimer?.cancel();
    _client?.close();
    _client = null;
    super.dispose();
  }
}
