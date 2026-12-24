# openbao-ios

Native UIKit + Web UI hybrid iOS app for [OpenBao](https://vault.deyaochen.com) (`dev.de0ch.openbao`).

## Features

- **Approvals Inbox (Native UIKit):** Pending & All Active tabs, ticking TTL countdowns, verified GitHub & Cloudflare token scope plates, red `EMERGENCY MAIN BYPASS` banner (with Face ID confirmation gate), separated untrusted requester notes, one-tap Approve, and inline Deny with optional reason.
- **APNs Push Notifications:** Registers device token with OpenBao (`POST /v1/sys/control-group/devices`), receives instant `time-sensitive` push alerts when an agent triggers a `control_group` request, supports interactive Lock Screen **Approve** / **Deny** actions (`APPROVAL_REQUEST`), and keeps the home-screen badge count synced.
- **Secrets Browser & Editor (Native UIKit):** KV v2 mount picker, folder navigation, fast recursive search across secret paths & `custom_metadata` descriptions, version history selector, masked fields with reveal toggle, one-tap local-only auto-expiring clipboard copy (`UIPasteboard` `.localOnly` + `.expirationDate`), live RFC 6238 TOTP code display (`CryptoKit`), and native secret + `custom_metadata` creation/editing.
- **Embedded Web UI Tab (Shared Session):** Loads OpenBao's full Ember Web UI in `WKWebView` with the native token injected into `localStorage["vault-token☃1"]` (zero double login), mobile viewport CSS polish, and a one-tap quick-jump bar for `>_ CLI`, Policies, Access, and Tools.
- **Security & Session Persistence:** Google OIDC sign-in via `ASWebAuthenticationSession` (with Token sign-in fallback), device-only Keychain storage (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), Face ID / Touch ID lock with configurable grace period, app-switcher privacy shield, and automatic token renewal.

## CI & TestFlight

Every push runs `.github/workflows/ios.yml` on `macos-26`:
1. Generates `OpenBao.xcodeproj` with `xcodegen`.
2. Runs `OpenBaoUITests` on an iPhone 17 simulator against `ios/stub/stub.py` and uploads screenshots + video (`replica-screens-light`).
3. Archives unsigned (`CODE_SIGNING_ALLOWED=NO`), then cloud-signs and uploads to TestFlight via App Store Connect API secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY`) on `main`.
