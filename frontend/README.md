# Flutter Web and Android client

This Flutter app signs in or registers against the FastAPI backend, protects the finance dashboard behind the saved session, and provides an explicit logout action. Access tokens use `flutter_secure_storage`; on Web this uses the plugin's Web Crypto-backed storage and requires a secure context (HTTPS, or localhost for development).

## Run locally

```powershell
flutter pub get
flutter run -d chrome
```

The Web API origin defaults to `http://127.0.0.1:8000`. Android emulator builds use `http://10.0.2.2:8000`; override it with `--dart-define=API_BASE_URL=...` for a physical device or deployment. Local HTTP is enabled only in Android debug builds. Set an HTTPS API origin for release builds.

To run on Android, use `flutter run` with an attached emulator/device. The separate `mobile/` folder contains a minimal client source package but no generated Android runner.
