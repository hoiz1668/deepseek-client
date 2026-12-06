import '../../l10n/app_strings.dart';

/// Отображаемые названия моделей. Внутренние ID — только для диагностики.
String modelDisplayName(String model) => switch (model) {
  'deepseek-flash' => 'DeepSeek V4.1 Flash',
  'deepseek-v4-pro' => 'DeepSeek V4 Pro',
  _ => AppStrings.current.t('chat.unknownModel'),
};
