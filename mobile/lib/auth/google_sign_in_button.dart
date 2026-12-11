import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:music_room/auth/google_id_token.dart';
import 'package:music_room/auth/google_web_popup.dart';
import 'package:music_room/core/config.dart';
import 'package:music_room/ui/widgets/widgets.dart';

// initialize() may only run once per app, whatever the number of buttons built
Future<void>? _initialized;
Future<void> _initGoogle() => _initialized ??= GoogleSignIn.instance.initialize(
  // On Android, serverClientId sets the ID token audience to the web client
  serverClientId: AppConfig.googleWebClientId,
);

bool _noCredential(GoogleSignInException e) =>
    e.description?.startsWith('No credential') ?? false;

/// Old Google Play services do not understand the button request and answer "no
/// credential", but they do understand the one-tap one, which also lists the accounts.
@visibleForTesting
Future<GoogleSignInAccount> googleAccount() async {
  try {
    return await GoogleSignIn.instance.authenticate();
  } on GoogleSignInException catch (e) {
    if (!_noCredential(e)) rethrow;
    // reportAllExceptions: closing the panel must stay a "canceled", not "no credential"
    final account = await GoogleSignIn.instance
        .attemptLightweightAuthentication(reportAllExceptions: true);
    if (account == null) rethrow;
    return account;
  }
}

/// What went wrong, in words that help fix it.
@visibleForTesting
String googleErrorMessage(GoogleSignInException e) {
  if (_noCredential(e)) {
    return 'No Google account found. Add one in the system settings, or update Google Play services.';
  }
  final detail = e.description ?? '';
  final reason = detail.isEmpty ? e.code.name : detail;
  return switch (e.code) {
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError =>
      'Google sign-in is not set up correctly on this device: $reason',
    _ => 'Google sign-in failed: $reason',
  };
}

/// "Continue with Google", the same button on every platform.
/// Android: opens the account picker. Web: opens Google's sign-in page in a popup
/// (One Tap is not used: Google stops showing it after it is closed a few times).
class GoogleSignInButton extends StatefulWidget {
  const GoogleSignInButton({
    super.key,
    required this.onIdToken,
    required this.onError,
    this.label = 'Continue with Google',
  });

  /// Same button for sign-in and for linking an account from the profile.
  final String label;

  /// Receives the Google ID token, to be exchanged with the API.
  final Future<void> Function(String idToken) onIdToken;
  final void Function(String message) onError;

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  static const _configured = AppConfig.googleWebClientId != '';

  Future<void>? _ready;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // The web popup needs no Google library setup
    if (_configured && !kIsWeb) _ready = _initGoogle();
  }

  Future<void> _tap() => kIsWeb ? _tapWeb() : _tapAndroid();

  Future<void> _tapAndroid() async {
    setState(() => _busy = true);
    try {
      await _ready;
      final account = await googleAccount();
      final idToken = account.authentication.idToken;
      // Our session replaces Google's: signing out lets the user pick another account next time
      unawaited(GoogleSignIn.instance.signOut());
      if (idToken == null) {
        widget.onError('Google did not return an identity. Please try again.');
        return;
      }
      await widget.onIdToken(idToken);
    } on GoogleSignInException catch (e) {
      // Closing the account picker is a choice, not an error
      if (e.code != GoogleSignInExceptionCode.canceled) {
        widget.onError(googleErrorMessage(e));
      }
    } catch (e) {
      widget.onError('Google sign-in failed: $e');
    } finally {
      _stopWaiting();
    }
  }

  Future<void> _tapWeb() async {
    // No spinner while the popup is open: closing it sends no signal, the button
    // must stay usable for another try
    final String? idToken;
    try {
      idToken = await googleWebPopup(AppConfig.googleWebClientId);
    } on GooglePopupException catch (e) {
      if (mounted) widget.onError(e.message);
      return;
    }
    if (idToken == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onIdToken(idToken);
    } finally {
      _stopWaiting();
    }
  }

  void _stopWaiting() {
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_configured) {
      return const AppButton(
        label: 'Google sign-in not configured',
        onPressed: null,
        icon: Icons.g_mobiledata_rounded,
      );
    }
    return AppButton(
      label: widget.label,
      isLoading: _busy,
      onPressed: _tap,
      icon: Icons.g_mobiledata_rounded,
    );
  }
}
