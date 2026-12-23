import 'package:flutter/widgets.dart';
import '../state/app_state.dart';

/// Respects the in-app language override, falling back to device locale.
bool useChinese(BuildContext context) {
  final mode = AppStateScope.maybeOf(context)?.languageMode;
  if (mode == AppLanguageMode.zh) return true;
  if (mode == AppLanguageMode.en) return false;
  return View.of(context).platformDispatcher.locale.languageCode == 'zh';
}

String copyFor(BuildContext context, String english, String chinese) =>
    useChinese(context) ? chinese : english;
