/// Пользовательская ошибка импорта, которую можно показать как есть.
///
/// В отличие от технических FormatException, здесь нет путей, SQL или
/// внутренних деталей — только размеры и понятное объяснение.
class ImportTooLargeException implements Exception {
  const ImportTooLargeException(this.message);

  final String message;

  @override
  String toString() => message;
}
