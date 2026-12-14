import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/storage/settings_controller.dart';

void main() {
  test('лимиты агента имеют безопасные значения по умолчанию', () {
    const settings = AppSettings();
    expect(settings.agentMaxSteps, AppSettings.defaultAgentMaxSteps);
    expect(settings.agentMaxTokens, AppSettings.defaultAgentMaxTokens);
    expect(settings.agentMaxCostUsd, AppSettings.defaultAgentMaxCostUsd);

    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.agentMaxSteps, settings.agentMaxSteps);
    expect(restored.agentMaxTokens, settings.agentMaxTokens);
    expect(restored.agentMaxCostUsd, settings.agentMaxCostUsd);
  });

  test('неизвестные значения лимитов заменяются на значения по умолчанию', () {
    final settings = AppSettings.fromJson({
      'agent_max_steps': 7,
      'agent_max_tokens': 5,
      'agent_max_cost_usd': 2.0,
    });
    expect(settings.agentMaxSteps, AppSettings.defaultAgentMaxSteps);
    expect(settings.agentMaxTokens, AppSettings.defaultAgentMaxTokens);
    expect(settings.agentMaxCostUsd, AppSettings.defaultAgentMaxCostUsd);
  });

  test('секретный режим выключен по умолчанию и сохраняется', () {
    const settings = AppSettings();
    expect(settings.secretMode, isFalse);
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.secretMode, isFalse);

    final enabled = settings.copyWith(secretMode: true);
    expect(enabled.secretMode, isTrue);
    expect(AppSettings.fromJson(enabled.toJson()).secretMode, isTrue);
  });

  test('лимиты агента применяются через copyWith', () {
    const settings = AppSettings();
    final updated = settings.copyWith(
      agentMaxSteps: 16,
      agentMaxTokens: 500000,
      agentMaxCostUsd: 0.5,
    );
    expect(updated.agentMaxSteps, 16);
    expect(updated.agentMaxTokens, 500000);
    expect(updated.agentMaxCostUsd, 0.5);
    // Остальные поля не меняются.
    expect(updated.model, settings.model);
    expect(updated.tools, settings.tools);
  });

  test('автономный агент — алиас secret_mode, запуск кода выключен', () {
    const settings = AppSettings();
    expect(settings.autonomousAgent, isFalse);
    expect(settings.autonomousCodeRun, isFalse);

    final enabled = settings.copyWith(secretMode: true);
    expect(enabled.autonomousAgent, isTrue);
    expect(enabled.autonomousCodeRun, isFalse);

    final run = enabled.copyWith(autonomousCodeRun: true);
    final restored = AppSettings.fromJson(run.toJson());
    expect(restored.secretMode, isTrue);
    expect(restored.autonomousCodeRun, isTrue);
  });

  test('новые поля настроек переживают сериализацию', () {
    const settings = AppSettings(
      locale: 'en',
      onboardingSkipped: true,
      providerId: 'openrouter',
      notifyOnComplete: false,
      backgroundWork: false,
      backgroundPermissionAsked: true,
      providerModels: {'openrouter': 'deepseek/deepseek-chat'},
      customProviders: [
        {'id': 'custom-1', 'label': 'LiteLLM'},
      ],
    );
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.locale, 'en');
    expect(restored.onboardingSkipped, isTrue);
    expect(restored.providerId, 'openrouter');
    expect(restored.notifyOnComplete, isFalse);
    expect(restored.backgroundWork, isFalse);
    expect(restored.backgroundPermissionAsked, isTrue);
    expect(restored.providerModels['openrouter'], 'deepseek/deepseek-chat');
    expect(restored.customProviders.single['label'], 'LiteLLM');
  });

  test('неизвестный язык сбрасывается на системный', () {
    expect(AppSettings.fromJson({'locale': 'de'}).locale, 'system');
    expect(AppSettings.normalizeLocale('ru'), 'ru');
  });
}
