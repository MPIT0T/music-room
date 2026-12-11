import 'package:material_ui/material_ui.dart';

/// For messages that belong to no screen: the session ended, a delegation ran out.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

void showAppMessage(String message) => messengerKey.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));
