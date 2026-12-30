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
* **Universal & 100% Offline:** Generates standard TOTP codes for **GitHub, Google, GitLab, AWS, Cloudflare, Discord, Microsoft**, and any RFC 6238 service with configurable algorithms (**SHA-1, SHA-256, SHA-512**), digit lengths (**6–8 digits**), and time periods (**15s, 30s, 60s**) producing identical codes on Android and Windows with zero internet required.
* **Flexible Enrollment:** Scan QR codes with the **Android camera scanner** (or from a QR screenshot/image), or paste any **Base32 setup key / `otpauth://totp/...` URI** on Windows or Android with a live code preview.
* **Dedicated 2FA Tab & Existing-Credential Linking:** View all live ticking codes with 30s countdowns and 1-tap copy, and **Attach to an Existing Credential** (auto-matching QR issuers like GitHub) or create a new entry, all synced encrypted across devices.

### Organization & Mistake Recovery
* **Favorites First:** Opens directly into **Favorites**, followed by **All Credentials**, **2FA**, and customizable categories (**Bank Info**, **Email Credentials**, **Others**, plus custom categories).
* **Drag-to-Reorder Everywhere:** Reorder credential cards, credential form fields, and categories via drag handles (`⋮⋮`), your custom sort order syncs across devices.
* **27 Category Icons & 16 Colors:** Includes icons for Social Media, Career & Tech, My Devices, Work & Office, Finance, and Security, plus a built-in strong password generator.
* **Automatic Version History & Trash:** Every edit automatically stores a snapshot of the previous version (last 10 edits per entry, synced encrypted across devices), and deletions move to **Settings → Recently Deleted (Trash)** for 1-click restoration.

### Hybrid Android ↔ Windows Sync (Latest-Wins)
1. **Priority 1: Local Wi-Fi Direct Sync (Zero Cloud):** Automatically discovers your paired device on the same Wi-Fi (UDP `48721`) using **Argon2id-derived** discovery fingerprints, verifies both devices hold the same Master Passphrase via mutual **HMAC-SHA256 challenge-response**, and merges entries directly over TCP.
2. **Priority 2: Encrypted Google Drive Fallback:** When devices aren't on the same Wi-Fi (or one app is closed), Privault syncs an encrypted `privault_cloud.privault` via Google Drive API v3 (`drive.appdata` hidden folder, no Google Drive desktop app needed).
3. **Offline-Safe Queue:** Edits always save locally first with atomic `.bak` rotation and automatically sync once Wi-Fi or internet returns. If the exact same entry is edited offline on both devices, the newest edit wins and the older edit is preserved as a `(Conflict Copy)`.

### External Storage One-Way Backup (`Device → External`)
* Automatically detects your paired external HDD / USB-OTG drive on connect (matching a unique `.privault_drive` UUID token on Windows even if drive letters change; persistent SAF folder URI + USB attach receiver on Android).
* Always pushes strictly one-way (**Device → External**) with atomic `.bak` rotation; unpaired USB drives are safely ignored.
* External `.privault` files can only be decrypted by uploading them inside Privault with your Master Passphrase.

---

## How to Set Up

### 1. Download the Latest Release
Go to [GitHub Releases](https://github.com/tanzimenvst/Privault/releases) and download the latest `Privault_v<version>.zip` archive. Inside you will find:
* `Privault_v<version>.apk` — Android app installer
* `Privault_Windows/` — Portable Windows desktop app (no installer required)

### 2. Install on Android & Windows
* **Android:** Copy `Privault_v<version>.apk` to your phone, tap it, and install *(allow "Install unknown apps" if prompted)*.
* **Windows:** Extract the `Privault_Windows/` folder to any permanent location (e.g. `C:\Privault\`) and launch `privault.exe`. *(When Windows Firewall prompts on first launch, allow both **Private** and **Public** networks so Local Wi-Fi Sync works cleanly.)*

### 3. Create Your Vault & Daily Unlock
1. Open Privault on your phone and laptop and set the **exact same Master Passphrase** on both devices (this encrypts your vault and pairs your devices automatically).
2. Enable **Fingerprint unlock** on Android and set a **4–8 digit PIN** on Windows for quick daily access.

### 4. Start Syncing & Backing Up
* **Local Wi-Fi Sync:** Works automatically with zero extra setup whenever both devices are open on the same Wi-Fi.
* **Google Drive Fallback (Optional):** Follow the **Google Drive OAuth Setup** section above under **Sync & USB → Connect Google Drive** so edits sync even when your laptop is closed or you're away from home.
* **External HDD / USB-OTG Backup (Optional):** Go to **Sync & USB → Pair External Storage** and choose a backup folder on your external drive, Privault will push an encrypted copy automatically whenever you plug it in.

---

## Google Drive OAuth Setup (Optional, Free ~3 Minutes)
Privault connects directly to Google Drive's API with **zero hardcoded developer credentials** (each user uses their own free Google Cloud OAuth client):
1. Open [Google Cloud Console](https://console.cloud.google.com/) and create a free project (no credit card needed).
2. Enable **Google Drive API** under *APIs & Services → Library*.
3. Under *Google Auth Platform → Audience*, select **External** and add your Gmail under *Test Users* (or configure *Branding* and click **Publish app** so login tokens don't expire every 7 days).
4. Under *Clients*, create an **OAuth client ID** of type **Desktop app**.
5. Open **Privault → Sync & USB → Connect Google Drive**, paste your Client ID & Client Secret, and sign in once.

---

## User Security & Privacy Guarantee
* **You Hold the Only Key (Zero-Knowledge):** Your Master Passphrase never leaves your devices. Every `.privault` file stored on your phone, laptop, Google Drive, or external drive is sealed with **Argon2id + AES-256-GCM**, so neither Google nor anyone who accesses the file can read it without your passphrase.
* **No Tracking, No Central Servers:** Privault has no accounts to sign up for, no telemetry, no ads, and no developer servers holding your data — the app works 100% offline.
* **Completely Isolated Per User:** Every user's vault, Argon2id Wi-Fi sync key, Google Drive hidden `appDataFolder`, and external drive pairing token are completely separate, even two Privault users on the same Wi-Fi network cannot see or sync with each other's vaults.
* **Protected While in Use:** Decrypted secrets live only in RAM while unlocked, auto-lock on inactivity or when switching apps, block screenshots and Recents previews on Android (`FLAG_SECURE`), and automatically clear copied secrets from the clipboard after 30 seconds.

## License
Distributed under the [MIT License](LICENSE).
