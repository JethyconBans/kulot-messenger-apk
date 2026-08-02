# Kulot Messenger — Internet APK

This is a real Flutter Android messenger starter that uses an HTTPS cloud backend instead of depending on your laptop and home Wi-Fi.

## Included

- Android Flutter app
- Register and login
- One-to-one real-time chat
- Online/offline indicator and last seen
- Messages stored while the receiver is offline
- Multi-device login sessions
- HTTPS fallback if the WebSocket is reconnecting
- PostgreSQL support for persistent cloud storage
- Render deployment blueprint
- APK and Play Store AAB build scripts
- Optional GitHub Actions APK builder

## Important limitation

Messages are stored for offline users, but phone push notifications are not included yet. When the receiver opens the app again, the saved messages appear. Firebase Cloud Messaging is required for notifications while the app is fully closed.

# Part 1 — Put the server online

## Easiest method: Render

1. Create a GitHub repository.
2. Upload this entire project to the repository.
3. Sign in to Render.
4. Select **New > Blueprint**.
5. Connect your GitHub repository.
6. Render reads `render.yaml` and creates:
   - `kulot-messenger-api`
   - `kulot-messenger-db`
7. Wait for the deployment to finish.
8. Open the web-service URL. You should see JSON with `"status": "online"`.
9. Copy the HTTPS URL, for example:

```text
https://kulot-messenger-api.onrender.com
```

The free Render database is suitable only for testing and currently expires after 30 days. Use a paid persistent PostgreSQL database before releasing the app publicly.

# Part 2 — Build the installable APK

Install Flutter and Android Studio first. Then open PowerShell:

```powershell
cd mobile
powershell -ExecutionPolicy Bypass -File .\build_apk.ps1 `
  -ApiUrl "https://YOUR-SERVER.onrender.com"
```

Output:

```text
mobile\KulotMessenger-Internet.apk
```

Install that APK on Android. It works through mobile data or any Wi-Fi because the server URL is built into the APK.

# Part 3 — Build for Google Play

```powershell
cd mobile
powershell -ExecutionPolicy Bypass -File .\build_aab.ps1 `
  -ApiUrl "https://YOUR-SERVER.onrender.com"
```

Output:

```text
mobile\KulotMessenger-PlayStore.aab
```

Before uploading to Google Play, configure your private upload keystore and release signing in the generated Flutter Android project. Never upload the keystore to GitHub.

# Build APK without installing Flutter locally

1. Upload the project to GitHub.
2. Open the repository's **Actions** tab.
3. Select **Build Android APK**.
4. Select **Run workflow**.
5. Paste your deployed HTTPS API URL.
6. Download the `KulotMessenger-Internet` artifact after the workflow succeeds.

# Local testing

Start the backend:

```powershell
cd backend
powershell -ExecutionPolicy Bypass -File .\start_server.ps1
```

Run Flutter on an emulator:

```powershell
cd mobile
powershell -ExecutionPolicy Bypass -File .\run_local.ps1 `
  -ApiUrl "http://10.0.2.2:5000"
```

For a real phone on the same Wi-Fi, replace `10.0.2.2` with the computer's IPv4 address.

# Main folders

- `backend/` — Flask-SocketIO API and database models
- `mobile/` — Flutter Android client
- `render.yaml` — cloud deployment configuration
- `.github/workflows/` — online APK build workflow
