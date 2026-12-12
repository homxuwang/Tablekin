import 'package:flutter/widgets.dart';

/// Use the device locale because the app shell previously supported only en_US.
bool useChinese(BuildContext context) =>
    View.of(context).platformDispatcher.locale.languageCode == 'zh';

String copyFor(BuildContext context, String english, String chinese) =>
    useChinese(context) ? chinese : english;
