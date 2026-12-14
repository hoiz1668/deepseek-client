import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_strings.dart';
import 'chat_provider.dart';
import 'provider_registry.dart';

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
    this.providerName,
  });

  final ApiHealth health;
  final ApiStatusReason reason;

  /// Время до первого токена или до ответа на лёгкий probe.
  final Duration? latency;
  final int? statusCode;
  final DateTime? checkedAt;

  /// Имя стороннего провайдера, если статус относится не к официальному
  /// DeepSeek. Для него тексты остаются прежними.
  final String? providerName;

  bool get isProblem =>
      health == ApiHealth.degraded ||
      health == ApiHealth.offline ||
      health == ApiHealth.noNetwork;

  AppStrings get _l10n => AppStrings.current;

  String? get _provider => providerName;

  String get title => switch (health) {
    ApiHealth.online => _l10n.t('status.online'),
    ApiHealth.degraded => switch (reason) {
      ApiStatusReason.slowResponse =>
        _provider == null
            ? _l10n.t('status.slow')
            : _l10n.t('status.providerSlow', {'provider': _provider!}),
      ApiStatusReason.rateLimited => _l10n.t('status.rateLimited'),
      _ =>
        _provider == null
            ? _l10n.t('status.degraded')
            : _l10n.t('status.providerDegraded', {'provider': _provider!}),
    },
    ApiHealth.offline => switch (reason) {
      ApiStatusReason.invalidKey => _l10n.t('status.invalidKey'),
      ApiStatusReason.paymentRequired => _l10n.t('status.payment'),
      ApiStatusReason.forbidden => _l10n.t('status.forbidden'),
      _ => _l10n.t('status.offline'),
    },
    ApiHealth.noNetwork => _l10n.t('status.noNetwork'),
    ApiHealth.unknown => _l10n.t('status.unknown'),
  };

  String get detail => switch (reason) {
    ApiStatusReason.healthy =>
      latency == null
          ? _l10n.t('status.healthyDetail')
          : _l10n.t('status.latency', {'latency': formatLatency(latency!)}),
    ApiStatusReason.slowResponse =>
      latency == null
          ? _l10n.t('status.slowNoLatency')
          : _l10n.t('status.slowDetail', {'latency': formatLatency(latency!)}),
    ApiStatusReason.rateLimited => _l10n.t('status.rateDetail'),
    ApiStatusReason.serviceUnavailable =>
      _provider == null
          ? _l10n.t('status.unavailable')
          : _l10n.t('status.providerUnavailable', {'provider': _provider!}),
    ApiStatusReason.serverError =>
      _provider == null
          ? _l10n.t('status.serverError')
          : _l10n.t('status.providerServerError', {'provider': _provider!}),
    ApiStatusReason.timeout => _l10n.t('status.timeout'),
    ApiStatusReason.connectionLost => _l10n.t('status.connectionLost'),
    ApiStatusReason.noInternet => _l10n.t('status.noInternetDetail'),
    ApiStatusReason.invalidKey => _l10n.t('status.invalidKeyDetail'),
    ApiStatusReason.forbidden => _l10n.t('status.forbiddenDetail'),
    ApiStatusReason.paymentRequired =>
      _provider == null
          ? _l10n.t('status.paymentDetail')
          : _l10n.t('status.providerPaymentDetail', {'provider': _provider!}),
    ApiStatusReason.unknownError => _l10n.t('status.unknownDetail'),
    ApiStatusReason.none => _l10n.t('status.checking'),
  };

  String get tooltip => '$title\n$detail';

  String get semanticsLabel => _provider == null
      ? _l10n.t('status.semantics', {'title': title})
      : _l10n.t('status.providerSemantics', {
          'provider': _provider!,
          'title': title,
        });

  static String formatLatency(Duration duration) {
    final ms = duration.inMilliseconds;
    if (ms < 1000) {
      return AppStrings.current.t('status.ms', {'value': ms});
    }
    var seconds = (ms / 1000).toStringAsFixed(1);
    if (AppStrings.current.locale.languageCode != 'en') {
      seconds = seconds.replaceAll('.', ',');
    }
    return AppStrings.current.t('status.seconds', {'value': seconds});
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
    this.transientRetryDelay = const Duration(seconds: 8),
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

  /// Задержка перед повторной проверкой после первого сетевого сбоя.
  final Duration transientRetryDelay;

  final http.Client Function() _clientFactory;
  final Future<bool> Function() _hasNetwork;
  final DateTime Function() _clock;
  http.Client? _client;

  http.Client _httpClient() => _client ??= _clientFactory();

  ApiStatusSnapshot _snapshot = const ApiStatusSnapshot();
  ApiStatusSnapshot get snapshot => _snapshot;

  String? _apiKey;
  String? get apiKey => _apiKey;
  ChatProvider? _provider;
  ChatProvider? get provider => _provider;
  String? _requestProviderId;

  bool _probing = false;
  DateTime? _lastProbeAt;
  DateTime? _backoffUntil;
  DateTime? _requestStartedAt;
  bool _sawToken = false;

  /// Растёт на каждом подтверждённом успехе. Позволяет отбросить запоздавший
  /// «красный» результат, пока проверяли сеть: иначе гонка показывала ошибку
  /// уже после того, как следующий запрос прошёл.
  int _successEpoch = 0;

  /// Сколько сетевых сбоев probe случилось подряд.
  int _transientFailures = 0;

  Timer? _startupTimer;
  Timer? _failureTimer;
  Timer? _confirmTimer;
  bool _disposed = false;

  bool get isProbing => _probing;

  void _bindProvider(ChatProvider provider) {
    if (_provider?.id == provider.id) {
      _provider = provider;
      return;
    }
    _startupTimer?.cancel();
    _failureTimer?.cancel();
    _confirmTimer?.cancel();
    _successEpoch++;
    _transientFailures = 0;
    _lastProbeAt = null;
    _backoffUntil = null;
    _requestProviderId = null;
    _provider = provider;
    _snapshot = const ApiStatusSnapshot();
    if (!_disposed) notifyListeners();
  }

  bool _matchesProvider(String? providerId) {
    if (providerId == null) return true;
    final current = _provider;
    if (current == null) return true;
    return current.id == providerId;
  }

  /// Запускает мониторинг. Первый активный probe отложен, чтобы радиомодуль
  /// успел проснуться и точка не мигнула красным при старте приложения.
  void start({required String? apiKey, ChatProvider? provider}) {
    if (provider != null) _bindProvider(provider);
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

  /// Привязывает индикатор к провайдеру и его ключу. При смене провайдера
  /// прежний статус сбрасывается.
  void updateProviderKey(ChatProvider provider, String? apiKey) {
    _bindProvider(provider);
    updateApiKey(apiKey);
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

      final active = _provider ?? ProviderRegistry.deepSeek;
      final uri = _provider == null ? Uri.parse(probeUrl) : active.modelsUri();
      final headers = _provider == null
          ? {'Authorization': 'Bearer $key'}
          : active.authHeaders(key);
      final response = await _httpClient()
          .get(uri, headers: headers)
          .timeout(probeTimeout);
      final latency = _clock().difference(started);
      _applyHttpStatus(response.statusCode, latency: latency);
    } on TimeoutException {
      if (!await _checkNetwork()) {
        _publishNoNetwork();
      } else {
        _publishTransientFailure(ApiStatusReason.timeout);
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('DeepSeek status probe failed: $error');
      }
      if (!await _checkNetwork()) {
        _publishNoNetwork();
      } else {
        _publishTransientFailure(ApiStatusReason.connectionLost);
      }
    } finally {
      _probing = false;
    }
  }

  /// Возврат из фона: проверяем, но не чаще, чем раз в 30 секунд.
  Future<void> probeIfStale() => probe();

  // ------------------------------------------------------- пассивный режим

  /// Вызывается прямо перед отправкой запроса в чат.
  void beginRequest({String? providerId}) {
    _requestProviderId = providerId;
    if (!_matchesProvider(providerId)) return;
    _failureTimer?.cancel();
    _requestStartedAt = _clock();
    _sawToken = false;
  }

  /// Первый токен пришёл — это и есть TTFT.
  void firstToken({String? providerId}) {
    if (!_matchesProvider(providerId ?? _requestProviderId)) return;
    if (_sawToken) return;
    _sawToken = true;
    _failureTimer?.cancel();
    final started = _requestStartedAt;
    final latency = started == null ? null : _clock().difference(started);
    _applyHttpStatus(200, latency: latency);
  }

  /// Запрос завершился успешно, но первый токен мог не отметиться.
  void requestSucceeded({String? providerId}) {
    if (!_matchesProvider(providerId ?? _requestProviderId)) return;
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
    String? providerId,
  }) {
    if (kDebugMode && error != null) {
      debugPrint('DeepSeek chat failure for status: $error');
    }
    final activeProvider = providerId ?? _requestProviderId;
    if (!_matchesProvider(activeProvider)) return;
    final epoch = _successEpoch;
    _failureTimer?.cancel();
    _failureTimer = Timer(failureConfirmationDelay, () {
      unawaited(
        _applyFailure(
          statusCode: statusCode,
          isTimeout: isTimeout,
          isNetwork: isNetwork,
          epoch: epoch,
          providerId: activeProvider,
        ),
      );
    });
  }

  Future<void> _applyFailure({
    int? statusCode,
    bool isTimeout = false,
    bool isNetwork = false,
    required int epoch,
    String? providerId,
  }) async {
    // Пока шла проверка, запрос мог уже пройти: тогда ошибка устарела.
    if (epoch != _successEpoch) return;
    if (!_matchesProvider(providerId)) return;

    if (statusCode != null) {
      _applyHttpStatus(statusCode);
      return;
    }

    final connected = await _checkNetwork();
    if (epoch != _successEpoch) return;
    if (!connected) {
      _publishNoNetwork();
      return;
    }

    if (isTimeout) {
      _publish(ApiHealth.offline, ApiStatusReason.timeout);
    } else if (isNetwork) {
      // SocketException и прочие транспортные сбои.
      _publish(ApiHealth.offline, ApiStatusReason.connectionLost);
    }
    // Остальные исключения (разбор ответа, ошибки нашего кода) про
    // доступность API ничего не говорят — индикатор не трогаем.
  }

  void _applyHttpStatus(int statusCode, {Duration? latency}) {
    if (statusCode == 200) {
      _successEpoch++;
      final slow = latency != null && latency > fastThreshold;
      _publish(
        slow ? ApiHealth.degraded : ApiHealth.online,
        slow ? ApiStatusReason.slowResponse : ApiStatusReason.healthy,
        latency: latency,
        statusCode: statusCode,
      );
      return;
    }

    // 4xx (кроме 401/402/403/429) — это ответ сервера, а не его падение.
    // 400/413/422 значат «запрос не принят», при этом API работает, и
    // красный индикатор вводил бы в заблуждение.
    if (_isClientError(statusCode)) {
      _publish(
        ApiHealth.online,
        ApiStatusReason.healthy,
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

  /// Первый сетевой сбой — ещё не повод краснеть.
  ///
  /// После пробуждения телефона первый запрос часто отваливается по таймауту,
  /// хотя API жив. Поэтому «офлайн» публикуем только со второй неудачи подряд,
  /// а между попытками быстро перепроверяем сами.
  void _publishTransientFailure(ApiStatusReason reason) {
    _transientFailures++;
    if (_transientFailures >= 2) {
      _publish(ApiHealth.offline, reason);
      return;
    }
    _confirmTimer?.cancel();
    _confirmTimer = Timer(transientRetryDelay, () {
      unawaited(probe(force: true));
    });
  }

  static bool _isClientError(int statusCode) =>
      statusCode >= 400 &&
      statusCode < 500 &&
      statusCode != 401 &&
      statusCode != 402 &&
      statusCode != 403 &&
      statusCode != 429;

  void _publish(
    ApiHealth health,
    ApiStatusReason reason, {
    Duration? latency,
    int? statusCode,
  }) {
    if (_disposed) return;
    final now = _clock();
    // Любой определённый статус, кроме «офлайн», сбрасывает счётчик
    // транзиентных сбоев: следующий единичный таймаут снова получит
    // вторую попытку, а не покраснеет сразу.
    if (health != ApiHealth.offline) {
      _transientFailures = 0;
      _confirmTimer?.cancel();
      _confirmTimer = null;
    }
    _snapshot = ApiStatusSnapshot(
      health: health,
      reason: reason,
      latency: latency,
      statusCode: statusCode,
      checkedAt: now,
      providerName:
          _provider != null && _provider!.id != ProviderRegistry.officialId
          ? _provider!.label
          : null,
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

  /// Публичная проверка наличия сети для быстрого offline-ответа перед
  /// отправкой сообщения. Ошибка определения сети не блокирует запрос.
  Future<bool> hasNetwork() => _checkNetwork();

  Future<bool> _checkNetwork() async {
    try {
      // Быстрая проверка сети не должна сама превращаться в долгое
      // ожидание: если платформа не ответила за 3 секунды, пробуем запрос.
      return await _hasNetwork().timeout(
        const Duration(seconds: 3),
        onTimeout: () => true,
      );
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
    _confirmTimer?.cancel();
    _apiKey = null;
    _provider = null;
    _requestProviderId = null;
    _client?.close();
    _client = null;
    super.dispose();
  }
}
