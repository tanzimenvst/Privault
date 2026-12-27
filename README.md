<p align="center">
  <img src="Icon.png" alt="Privault Logo" width="88" />
</p>

<h1 align="center">Privault</h1>

<p align="center">
  <strong>Offline-First, End-to-End Encrypted Credential Vault &amp; Built-in 2FA Authenticator for Android &amp; Windows</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Android%20%26%20Windows-0B2C5D?style=flat-square&logo=flutter&logoColor=white" alt="Flutter Android & Windows" />
  <img src="https://img.shields.io/badge/Encryption-Argon2id%20%2B%20AES--256--GCM-0F766E?style=flat-square" alt="Argon2id + AES-256-GCM" />
  <img src="https://img.shields.io/badge/2FA-RFC%206238%20TOTP-059669?style=flat-square" alt="RFC 6238 TOTP" />
  <img src="https://img.shields.io/badge/Sync-Local%20Wi--Fi%20%2B%20Google%20Drive-2563EB?style=flat-square" alt="Hybrid Sync" />
  <img src="https://img.shields.io/badge/License-MIT-475569?style=flat-square" alt="MIT License" />
</p>

---

## Workflow Showcase

![Privault Encrypted Cross-Platform Workflow](docs/privault_workflow.svg)

---

## Key Features

### Security & Encryption
* **Portable `.privault` Container (`PVLT` v1):** Every local vault, sync payload, and external backup is encrypted with **Argon2id** (16 MiB, 3 iterations, 2 lanes, 32-byte random salt) + **AES-256-GCM** (random 96-bit nonce + authenticated header AAD).
* **Platform-Native Daily Unlock:**
  * **Android:** Fingerprint / Biometric unlock via `BiometricPrompt` + hardware-backed **Android Keystore (AES-256-GCM)** + `FLAG_SECURE` screenshot blocking + instant lock on backgrounding.
  * **Windows:** 4–8 digit PIN unlock wrapped with **Windows DPAPI (`crypt32.dll`)** + progressive failed-attempt lockout backoff + Master Passphrase recovery.
* **Runtime Hygiene:** Decrypted credentials live only in RAM while unlocked, auto-lock after configurable inactivity, and clipboard auto-clears copied secrets after 30 seconds.

### Built-in 2FA Authenticator (Universal RFC 6238 TOTP)
* **Universal & 100% Offline:** Generates standard TOTP codes for **GitHub, Google, GitLab, AWS, Cloudflare, Discord, Microsoft**, and any RFC 6238 service with configurable algorithms (**SHA-1, SHA-256, SHA-512**), digit lengths (**6–8 digits**), and time periods (**15s, 30s, 60s**)—producing identical codes on Android and Windows with zero internet required.
* **Flexible Enrollment:** Scan QR codes with the **Android camera scanner** (or from a QR screenshot/image), or paste any **Base32 setup key / `otpauth://totp/...` URI** on Windows or Android with a live code preview.
* **Dedicated 2FA Tab & Existing-Credential Linking:** View all live ticking codes with 30s countdowns and 1-tap copy, and **Attach to an Existing Credential** (auto-matching QR issuers like GitHub) or create a new entry—all synced encrypted across devices.

### Organization & Mistake Recovery
* **Favorites First:** Opens directly into **Favorites**, followed by **All Credentials**, **2FA**, and customizable categories (**Bank Info**, **Email Credentials**, **Others**, plus custom categories).
* **Drag-to-Reorder Everywhere:** Reorder credential cards, credential form fields, and categories via drag handles (`⋮⋮`)—your custom sort order syncs across devices.
* **27 Category Icons & 16 Colors:** Includes icons for Social Media, Career & Tech, My Devices, Work & Office, Finance, and Security, plus a built-in strong password generator.
* **Automatic Version History & Trash:** Every edit automatically stores a snapshot of the previous version (last 10 edits per entry, synced encrypted across devices), and deletions move to **Settings → Recently Deleted (Trash)** for 1-click restoration.

### Hybrid Android ↔ Windows Sync (Latest-Wins)
1. **Priority 1 — Local Wi-Fi Direct Sync (Zero Cloud):** Automatically discovers your paired device on the same Wi-Fi (UDP `48721`) using **Argon2id-derived** discovery fingerprints, verifies both devices hold the same Master Passphrase via mutual **HMAC-SHA256 challenge-response**, and merges entries directly over TCP.
2. **Priority 2 — Encrypted Google Drive Fallback:** When devices aren't on the same Wi-Fi (or one app is closed), Privault syncs an encrypted `privault_cloud.privault` via Google Drive API v3 (`drive.appdata` hidden folder—no Google Drive desktop app needed).
3. **Offline-Safe Queue:** Edits always save locally first with atomic `.bak` rotation and automatically sync once Wi-Fi or internet returns. If the exact same entry is edited offline on both devices, the newest edit wins and the older edit is preserved as a `(Conflict Copy)`.

### External Storage One-Way Backup (`Device → External`)
* Automatically detects your paired external HDD / USB-OTG drive on connect (matching a unique `.privault_drive` UUID token on Windows even if drive letters change; persistent SAF folder URI + USB attach receiver on Android).
* Always pushes strictly one-way (**Device → External**) with atomic `.bak` rotation; unpaired USB drives are safely ignored.
* External `.privault` files can only be decrypted by uploading them inside Privault with your Master Passphrase.

---

## Google Drive OAuth Setup (Optional, Free ~3 Minutes)
Privault connects directly to Google Drive's API with **zero hardcoded developer credentials** (each user uses their own free Google Cloud OAuth client):
1. Open [Google Cloud Console](https://console.cloud.google.com/) and create a free project (no credit card needed).
2. Enable **Google Drive API** under *APIs & Services → Library*.
3. Under *Google Auth Platform → Audience*, select **External** and add your Gmail under *Test Users* (or configure *Branding* and click **Publish app** so login tokens don't expire every 7 days).
4. Under *Clients*, create an **OAuth client ID** of type **Desktop app**.
5. Open **Privault → Sync & USB → Connect Google Drive**, paste your Client ID & Client Secret, and sign in once.

---

## Building from Source

### Prerequisites
* Flutter SDK (stable, Dart 3.14+)
* **Android:** JDK 17 + Android SDK (API 36)
* **Windows:** Visual Studio 2022 Build Tools (*Desktop development with C++*) + Windows Developer Mode enabled during build

### Setup & Build
```powershell
# 1. Clone the repository
git clone https://github.com/tanzimenvst/Privault.git
cd Privault

# 2. Create your local gitignored secrets file from the template
Copy-Item lib\core\config\secrets.example.dart lib\core\config\secrets.dart

# 3. Install dependencies, analyze, and run all automated tests
flutter pub get
flutter analyze
flutter test

# 4. Build both Windows & Android releases and package releases/Privault_v<version>.zip
#    (contains Privault_v<version>.apk + Privault_Windows/)
powershell -ExecutionPolicy Bypass -File .\package_release.ps1 -BuildFirst
```

---

## Security & Privacy Guarantee
* `.gitignore` excludes `*.privault`, `*.bak`, `*.dpapi`, `.privault_drive`, `lib/core/config/secrets.dart`, `client_secret*.json`, `*.jks`, `*.keystore`, `local_private/`, and `releases/`.
* Every user's vault, Argon2id LAN authentication key, external drive marker, and Google Drive `appDataFolder` are 100% isolated by their own Master Passphrase and account.

## License
Distributed under the [MIT License](LICENSE).
