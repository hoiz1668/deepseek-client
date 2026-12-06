import 'package:ownkey/features/chat/widgets/image_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(WidgetTester tester, List<String> paths) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showImageGallery(context, paths: paths),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
  }

  testWidgets('просмотр листает фото и закрывается', (tester) async {
    // Файлов нет — галерея покажет заглушку, но навигация работает.
    await open(tester, const ['/nonexistent/a.png', '/nonexistent/b.png']);

    expect(find.byType(ImageGallery), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(ImageGallery), findsNothing);
  });

  testWidgets('галерея не открывается без картинок', (tester) async {
    await open(tester, const []);
    expect(find.byType(ImageGallery), findsNothing);
  });
}
