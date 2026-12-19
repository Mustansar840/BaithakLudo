// Generated in CI from android/app/google-services.json
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return android;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return android;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBXEyRHJON-XD6_1XtyuQPSTmLhK_sxTQE',
    appId: '1:861860585171:android:a6b07b20464a3d48767e26',
    messagingSenderId: '861860585171',
    projectId: 'baithak-ludo',
    storageBucket: 'baithak-ludo.firebasestorage.app',
  );
}
