# Baithak Ludo - Claude fresh (branch: claude-fresh-v3)

Claude chat se copy kiya gaya fresh code: multiplayer Ludo + Agora voice seats + host controls.

## Files
- `lib/` main, core, board, voice, room, room_screen
- `functions/` Cloud Functions (europe-west1) + `.env.example`
- `database.rules.json`, `firestore.rules`, `firebase.json`
- `android/app/src/main/AndroidManifest.xml`, `android/app/proguard-rules.pro`
- `ios/Runner/Info.plist.additions.xml` (keys Info.plist mein add karo)

## APK build
GitHub Actions > "Build Baithak Ludo APK" > Run workflow > branch `claude-fresh-v3`.
Workflow purane `Baithak-Ludo.zip` se android/ios scaffolding, `google-services.json`
aur `lib/firebase_options.dart` le kar fresh code ke saath APK banata hai.
Artifact: `baithak-ludo-apk`.

## Zaroori setup (voice/game chalne ke liye)
1. `lib/core.dart` mein `kAgoraAppId` asli Agora App ID se badlo.
2. `functions/.env` banao (`.env.example` dekho) - App ID + Primary Certificate.
   `.env` commit mat karo.
3. Firebase: Anonymous Auth ON, Realtime Database + Firestore banao,
   `firebase deploy --only functions,database,firestore:rules`
4. `assets/sfx/` mein dice/step/kill/home/win mp3 rakho (na hon to bhi app chalega, sound nahi aayega).

## Notes
Claude files mein kuch shared helpers missing thay (kColors/gridPos/legalMoves/fns
waghera) aur room.dart ka API room_screen se match nahi karta tha - woh
`core.dart`/`room.dart` mein implement kiye gaye hain, comments mein note hai.
