/// Русские формы множественного числа: 1 чат, 2 чата, 5 чатов.
String pluralRu(int count, String one, String few, String many) {
  final mod100 = count.abs() % 100;
  final mod10 = count.abs() % 10;
  if (mod100 >= 11 && mod100 <= 14) return many;
  if (mod10 == 1) return one;
  if (mod10 >= 2 && mod10 <= 4) return few;
  return many;
}
