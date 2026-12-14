import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/api/chat_provider.dart';
import 'package:ownkey/core/api/provider_registry.dart';
import 'package:ownkey/core/storage/key_store.dart';
import 'package:ownkey/core/storage/settings_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('validateProviderBaseUrl', () {
    test('разрешает только https без логина, query и чужого порта', () {
      expect(validateProviderBaseUrl('https://openrouter.ai/api/v1'), isNull);
      expect(
        validateProviderBaseUrl('https://gateway.example.com:443/v1'),
        isNull,
      );
      expect(
        validateProviderBaseUrl('http://openrouter.ai/api/v1'),
        ProviderUrlError.notHttps,
      );
      expect(
        validateProviderBaseUrl('https://user:pass@example.com/v1'),
        ProviderUrlError.userInfo,
      );
      expect(
        validateProviderBaseUrl('https:///v1'),
        ProviderUrlError.missingHost,
      );
      expect(
        validateProviderBaseUrl('https://example.com:8443/v1'),
        ProviderUrlError.nonStandardPort,
      );
      expect(
        validateProviderBaseUrl('https://example.com/v1?x=1'),
        ProviderUrlError.queryOrFragment,
      );
      for (final host in [
        'https://localhost/v1',
        'https://127.0.0.1/v1',
        'https://10.0.0.5/v1',
        'https://192.168.1.10/v1',
        'https://169.254.169.254/v1',
        'https://[::1]/v1',
        'https://printer.local/v1',
      ]) {
        expect(
          validateProviderBaseUrl(host),
          ProviderUrlError.privateHost,
          reason: host,
        );
      }
      expect(validateProviderBaseUrl('https://8.8.8.8/v1'), isNull);
      expect(validateProviderBaseUrl(''), ProviderUrlError.empty);
    });
  });

  group('ProviderRegistry', () {
    test('встроенные профили и их возможности', () {
      final registry = ProviderRegistry.fromSettings(const AppSettings());
      expect(
        registry.ids,
        containsAll(['deepseek', 'openrouter', 'siliconflow']),
      );

      final deepseek = registry.byId('deepseek')!;
      expect(deepseek.supportsWebSearch, isTrue);
      expect(deepseek.supportsDocuments, isTrue);
      expect(deepseek.supportsImages, isTrue);
      expect(deepseek.capabilities.thinkingObject, isTrue);
      expect(deepseek.capabilities.reasoningEffort, isTrue);

      final openrouter = registry.byId('openrouter')!;
      expect(openrouter.normalizedBaseUrl, 'https://openrouter.ai/api/v1');
      expect(openrouter.supportsWebSearch, isFalse);
      expect(openrouter.supportsDocuments, isFalse);
      expect(openrouter.supportsImages, isFalse);
      expect(openrouter.supportsAttachments, isFalse);
      expect(openrouter.capabilities.thinkingObject, isFalse);
      expect(openrouter.capabilities.reasoningObject, isTrue);
      expect(openrouter.capabilities.reasoningEffort, isFalse);
      expect(openrouter.supportsReasoning, isTrue);
      expect(
        openrouter.resolveModel('deepseek-flash'),
        'deepseek/deepseek-chat',
      );
      expect(
        openrouter.chatUri().toString(),
        'https://openrouter.ai/api/v1/chat/completions',
      );

      final silicon = registry.byId('siliconflow')!;
      expect(silicon.normalizedBaseUrl, 'https://api.siliconflow.cn/v1');
      expect(silicon.resolveModel('deepseek-flash'), contains('DeepSeek'));
      expect(silicon.capabilities.enableThinkingBool, isTrue);
      expect(silicon.supportsReasoning, isTrue);
    });

    test(
      'старый custom-профиль с reasoning_effort мигрирует на reasoning object',
      () {
        const settings = AppSettings(
          customProviders: [
            {
              'id': 'custom-legacy',
              'label': 'Legacy',
              'base_url': 'https://legacy.example.com/v1',
              'capabilities': {
                'thinking_object': false,
                'reasoning_effort': true,
                'stream_usage': true,
              },
            },
          ],
        );
        final custom = ProviderRegistry.fromSettings(settings)
            .byId('custom-legacy')!;
        expect(custom.capabilities.reasoningObject, isTrue);
        expect(custom.capabilities.reasoningEffort, isFalse);
      },
    );

    test(
      'пользовательский профиль читается из настроек, битый URL отбрасывается',
      () {
        const settings = AppSettings(
          customProviders: [
            {
              'id': 'custom-ok',
              'label': 'My proxy',
              'base_url': 'https://proxy.example.com/v1',
              'auth': 'api_key_header',
              'model_aliases': {'deepseek-flash': 'deepseek-chat'},
              'capabilities': {
                'thinking_object': true,
                'reasoning_object': false,
                'reasoning_effort': false,
                'enable_thinking': true,
                'server_tools': false,
                'files_api': false,
                'image_input': true,
                'usage_cache_tokens': true,
                'stream_usage': false,
              },
              'validation': 'chat',
            },
            {
              'id': 'custom-bad',
              'label': 'Bad HTTP',
              'base_url': 'http://insecure.example.com/v1',
            },
            {
              'id': 'deepseek',
              'label': 'Fake official',
              'base_url': 'https://evil.example.com',
            },
          ],
          providerAliases: {
            'custom-ok': {'deepseek-flash': 'override-model'},
          },
        );
        final registry = ProviderRegistry.fromSettings(settings);
        expect(registry.byId('custom-bad'), isNull);
        final custom = registry.byId('custom-ok')!;
        expect(custom.label, 'My proxy');
        expect(custom.auth, ProviderAuth.apiKeyHeader);
        expect(custom.capabilities.thinkingObject, isTrue);
        expect(custom.capabilities.reasoningObject, isFalse);
        expect(custom.capabilities.enableThinkingBool, isTrue);
        expect(custom.capabilities.streamUsage, isFalse);
        expect(custom.validation, ProviderValidation.chat);
        expect(custom.resolveModel('deepseek-flash'), 'override-model');
        expect(custom.resolveModel('deepseek-v4-pro'), 'deepseek-v4-pro');
        expect(custom.authHeaders('k'), {'x-api-key': 'k'});
        // Нельзя подменить встроенный профиль пользовательским с тем же id.
        expect(registry.byId('deepseek')!.baseUrl, 'https://api.deepseek.com');
      },
    );

    test('переопределение алиасов влияет на встроенный профиль', () {
      const settings = AppSettings(
        providerAliases: {
          'openrouter': {'deepseek-flash': 'deepseek/deepseek-v3'},
        },
      );
      final openrouter = ProviderRegistry.fromSettings(settings)
          .byId('openrouter')!;
      expect(openrouter.resolveModel('deepseek-flash'), 'deepseek/deepseek-v3');
      expect(
        openrouter.resolveModel('deepseek-v4-pro'),
        'deepseek/deepseek-r1',
      );
    });
  });

  test('валидация API-ключа запрещает управляющие символы', () {
    expect(isValidProviderApiKey('sk-valid_key-123'), isTrue);
    expect(isValidProviderApiKey('sk-bad\nkey'), isFalse);
    expect(isValidProviderApiKey('sk-bad\u0000key'), isFalse);
    expect(isValidProviderApiKey(''), isFalse);
    expect(isValidProviderApiKey('a' * 4097), isFalse);
  });

  group('KeyStore: ключи по провайдерам', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('старый ключ DeepSeek переносится в provider_key_deepseek', () async {
      FlutterSecureStorage.setMockInitialValues({
        'deepseek_api_key': 'legacy-test-value',
      });
      final store = KeyStore();
      expect(await store.read(), 'legacy-test-value');
      const storage = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );
      expect(
        await storage.read(key: 'provider_key_deepseek'),
        'legacy-test-value',
      );
      expect(await storage.read(key: 'deepseek_api_key'), isNull);
    });

    test('ключи разных провайдеров не смешиваются', () async {
      final store = KeyStore();
      await store.writeProvider('deepseek', 'sk-deepseek');
      await store.writeProvider('openrouter', 'sk-or');

      expect(await store.read(), 'sk-deepseek');
      expect(await store.readProvider('deepseek'), 'sk-deepseek');
      expect(await store.readProvider('openrouter'), 'sk-or');
      expect(await store.readProvider('siliconflow'), isNull);

      await store.deleteProvider('openrouter');
      expect(await store.readProvider('openrouter'), isNull);
      expect(await store.read(), 'sk-deepseek');
    });
  });

  test('новые поля провайдеров переживают сериализацию настроек', () {
    const settings = AppSettings(
      experimentalProviders: true,
      providerAliases: {
        'openrouter': {'deepseek-flash': 'deepseek/deepseek-v3'},
      },
      customProviders: [
        {'id': 'custom-1', 'label': 'Proxy', 'base_url': 'https://x.test'},
      ],
    );
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.experimentalProviders, isTrue);
    expect(
      restored.providerAliases['openrouter']?['deepseek-flash'],
      'deepseek/deepseek-v3',
    );
    expect(restored.customProviders.single['id'], 'custom-1');
  });
}
