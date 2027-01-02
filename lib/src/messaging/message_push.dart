import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'messaging_api.dart';

/// Firebase is initialized only on a live, configured device after explicit opt-in.
abstract final class MessagePush {
  static const _project = String.fromEnvironment('SMA_FIREBASE_PROJECT_ID');
  static const _app = String.fromEnvironment('SMA_FIREBASE_APP_ID');
  static const _key = String.fromEnvironment('SMA_FIREBASE_API_KEY');
  static const _sender = String.fromEnvironment('SMA_FIREBASE_SENDER_ID');
  static const _vapid = String.fromEnvironment('SMA_FIREBASE_VAPID_KEY');

  static bool get configured =>
      _project.isNotEmpty &&
      _app.isNotEmpty &&
      _key.isNotEmpty &&
      _sender.isNotEmpty &&
      (!kIsWeb || _vapid.isNotEmpty);

  static Future<String> register() async {
    try {
      if (!configured) {
        throw const MessagingError(
          'Push alerts are unavailable on this device.',
        );
      }
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: _key,
            appId: _app,
            messagingSenderId: _sender,
            projectId: _project,
          ),
        );
      }
      final messaging = FirebaseMessaging.instance;
      if (!await messaging.isSupported()) {
        throw const MessagingError(
          'Push alerts are unavailable on this device.',
        );
      }
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        throw const MessagingError(
          'Allow notifications on this device or turn off Push.',
        );
      }
      final token = await messaging.getToken(vapidKey: kIsWeb ? _vapid : null);
      if (token != null && token.isNotEmpty) return token;
    } on MessagingError {
      rethrow;
    } catch (_) {
      // Provider errors may include device identifiers.
    }
    throw const MessagingError(
      'Could not enable push alerts. Try again or turn off Push.',
    );
  }
}
