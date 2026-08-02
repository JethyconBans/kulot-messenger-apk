# Mobile app

The cloud URL is compiled into the APK with a Dart define:

```powershell
flutter build apk --release --dart-define="API_URL=https://your-api.example.com"
```

`build_apk.ps1` performs this command and copies the result to `KulotMessenger-Internet.apk`.
