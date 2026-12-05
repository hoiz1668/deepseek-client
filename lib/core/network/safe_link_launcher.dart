import 'package:url_launcher/url_launcher.dart';

/// Открывает только обычные веб-ссылки. Не даёт ответу модели/серверу
/// запускать `intent://`, `file://`, `market://` и другие схемы.
Future<bool> openSafeExternalLink(String value) async {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !uri.hasAuthority || uri.userInfo.isNotEmpty) {
    return false;
  }
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;
  if (uri.host.isEmpty) return false;

  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
