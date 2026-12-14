import 'package:flutter/widgets.dart';

/// Пропускает layout-анимации на кадр смены ориентации.
///
/// При повороте экрана ширина текста меняется скачком, а `AnimatedSize`,
/// `AnimatedContainer` и `AnimatedPadding` продолжают интерполировать старые
/// размеры — текст на 150–320 мс оказывается зажат/обрезан и «разворачивается»
/// только после окончания анимации. В первый кадр после смены ориентации
/// возвращаем `true`, чтобы подставить `Duration.zero`, а затем снова включаем
/// обычные анимации для сворачивания панелей и клавиатуры.
mixin SkipLayoutAnimationOnRotation<T extends StatefulWidget> on State<T> {
  Orientation? _lastOrientation;
  bool _skipLayoutAnimation = false;

  bool get skipLayoutAnimationOnRotation => _skipLayoutAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final changed = _lastOrientation != null && _lastOrientation != orientation;
    _lastOrientation = orientation;
    if (!changed) return;
    _skipLayoutAnimation = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_skipLayoutAnimation) return;
      setState(() => _skipLayoutAnimation = false);
    });
  }
}
