import '../config/app_config.dart';

String? inviteCodeFromLink(Uri uri) {
  String? code;
  if (uri.scheme == 'tablekin' && uri.host == 'join' && uri.path.isEmpty) {
    code = uri.queryParameters['code'];
  } else if (uri.scheme == 'https' &&
      uri.host == Uri.parse(AppConfig.productionApiBaseUrl).host &&
      uri.pathSegments.length == 2 &&
      const {'invite', 'k'}.contains(uri.pathSegments.first)) {
    code = uri.pathSegments.last;
  }
  if (code == null || !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(code)) return null;
  return code.toUpperCase();
}
