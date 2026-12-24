# Privault

Personal offline-first encrypted credential manager for **Android** and **Windows**.

## Features
- **Security & Encryption**
  - Portable `.privault` encrypted container using **Argon2id + AES-256-GCM** (authenticated encryption with header AAD).
  - **Android:** Fingerprint / Biometric unlock via Android Keystore + `FLAG_SECURE` screenshot blocking + auto-lock on backgrounding.
  - **Windows:** Local 4–8 digit PIN unlock with failed-attempt lockout backoff + Master Passphrase recovery.
  - Clipboard auto-clears sensitive secrets after 30 seconds; inactivity auto-lock wipes keys from RAM.
- **Categories & Credentials**
  - Built-in templates for **Bank Info**, **Email Credentials**, and **Others**, plus custom categories & custom masked fields.
  - Built-in cryptographic strong password generator.
- **Hybrid Android ↔ Windows Sync (Latest-Wins)**
  1. **Local Wi-Fi Direct Sync (Priority 1):** Auto-discovers your other paired device on the same Wi-Fi (UDP + mutually authenticated encrypted TCP) with zero cloud traffic.
  2. **Google Drive Encrypted Fallback (Priority 2):** Direct Google Drive API v3 (`drive.appdata` hidden folder — no Google Drive desktop app required). Only ciphertext is ever uploaded.
  3. **Offline-Safe Queue:** Edits always save locally first and merge automatically when Wi-Fi or internet reconnects (preserves `(Conflict Copy)` if the same entry was edited offline on both devices).
- **External Storage One-Way Backup (`Device → External`)**
  - Automatically detects your paired USB/external drive and pushes a fresh encrypted `privault_backup.privault` with atomic `.bak` rotation.
  - External files can only be decrypted by uploading them inside Privault with your Master Passphrase.

## Google Drive OAuth Setup (Free, ~3–5 Minutes)
1. Open [Google Cloud Console](https://console.cloud.google.com/) and create a free project (no billing/credit card required).
2. Enable **Google Drive API** under *APIs & Services → Library*.
3. Configure **OAuth Consent Screen** (External → add your Gmail under *Test Users*).
4. Under *APIs & Services → Credentials*, create an **OAuth client ID** of type **Desktop app**.
5. Open Privault → **Sync & USB** → **Connect Google Drive**, paste your Client ID & Client Secret, and sign in once.

## Building & Packaging Release Versions
1. Bump `version:` in `pubspec.yaml` (e.g. `1.0.0+1` → `1.0.1+2`).
2. Run the packaging script to build and create a local zip at `releases/Privault_v<version>.zip` (containing `Privault.apk` and `Privault_Windows/`). The `releases/` folder is gitignored—upload the zip to **GitHub → Releases**:
```powershell
# Run automated tests & analyzer
flutter analyze
flutter test

# Build & package local releases/Privault_v<version>.zip
powershell -ExecutionPolicy Bypass -File .\package_release.ps1 -BuildFirst
```

## Security Notice for Private GitHub Backups
`.gitignore` automatically excludes `*.privault`, `lib/core/config/secrets.dart`, `*.jks`, and `android/key.properties`. Never commit vault backups, OAuth secrets, or Android signing keys.
