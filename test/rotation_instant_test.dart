import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/widgets/rotation_instant.dart';

class _Probe extends StatefulWidget {
  const _Probe({required this.onBuild});

  final ValueChanged<bool> onBuild;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with SkipLayoutAnimationOnRotation {
  @override
  Widget build(BuildContext context) {
    widget.onBuild(skipLayoutAnimationOnRotation);
    return const SizedBox.shrink();
  }
}

void main() {
  testWidgets(
    'смена ориентации пропускает layout-анимацию только на один кадр',
    (tester) async {
      bool? skip;
      Widget app(Size size) => MediaQuery(
        data: MediaQueryData(size: size),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _Probe(onBuild: (value) => skip = value),
        ),
      );

      await tester.pumpWidget(app(const Size(400, 800)));
      expect(skip, isFalse);

      await tester.pumpWidget(app(const Size(800, 400)));
      expect(skip, isTrue);

      await tester.pump();
      expect(skip, isFalse);
    },
  );
}
