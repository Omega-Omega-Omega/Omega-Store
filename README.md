# Omega Store

Omega Store 1.0.0 (13) is an iPhone and iPad fork of [SideStore at 61338251](https://github.com/SideStore/SideStore/tree/613382511840fe3a8bcbb604eeb16edee492ce8e). Use the [Mac installer](https://github.com/Omega-Omega-Omega/Omega-Loader#readme) for initial provisioning. The app targets iOS and iPadOS 15 or later. The bundled Omega LocSim 3.5.0 requires 17.4 or later.

## Using the Store

- **Today** features the local Omega collection. Open the account button for pairing, LocalDevVPN, Apple sign-in and a live connection check. Use the same account and team as in Loader.
- **Browse** searches bundled apps and the visible apps in subscribed sources. It matches names, developers, bundle IDs, subtitles and sources. The local collection lists Omega Store and Omega LocSim. Tap the Store to manage installed apps or LocSim to see previews, the edition and replacement information.
- **Sources** starts with [Omega Apps](https://raw.githubusercontent.com/Omega-Omega-Omega/Omega-LocSim/main/omega-apps.json), a removable subscription with a bundled offline snapshot. It previews new repositories and asks before subscribing. Add a trusted AltStore or SideStore source URL or inspect a recommended source. Swipe a subscription to remove it. **Source News** on Today opens updates from subscribed feeds.
- **My Apps** accepts IPAs from Files or a download link. Today has the same shortcut. The connection button in My Apps opens device setup and diagnostics. Use **Refresh All** before signatures expire. Store renewal checks the installed app and widget against their new signing profiles. It requires no Store subscription and keeps the installed version.
- **Settings** includes diagnostics, pairing files, verification services, background refresh, expiration alerts, install options, backup and recovery. Use Account & Advanced Settings for additional options and the app icon picker. Full Artwork shows the complete centered Store face without the LocSim fold.

Keep the local VPN connected on Wi-Fi for device operations. Signing requires network access and valid Apple authorization. Background refresh depends on system scheduling, usable credentials and a working device connection. A lost pairing record or expired Store can require the Mac again. The operating system and account still determine which apps, extensions and entitlements can be installed.

## First renewal and verification

After Loader transfers the pairing file, open Today’s account button, connect LocalDevVPN and wait for **Device connection verified**. Sign in on the device using the same team. Disconnect USB and tap **Refresh Omega Store**. Setup reports success only after it sees a later expiry. Some teams can reuse the current profile until closer to expiration.

If local verification reports HTTP 401, HTTP 503 or a pending ADI session, use **Use Loader Verification** in setup. This optional mode uses a separate app-generated identifier and verification data with `mac-ani.jkcoxson.com`. It stays on that provider until you choose **Use Standard Verification**. The server does not receive the Apple Account password or sign-in codes. The app uses device-only Keychain storage for the account and signing identity. Never share signing files, device pairing records, passwords or codes in chat.

### App signing and the certificate limit

The Xcode-assisted installation can renew the Store’s profiles without a local signing key. To install new IPAs and binary updates, open **Settings → App Signing & Entitlements**. If **Ready to Sign** appears, setup is complete. **Test On-Device Signing** signs temporary copies and checks the signatures, without installing another app or registering a new identifier.

If Apple has reached its certificate limit, avoid repeated submissions. Omega Store looks for an existing identity first. Use **Use Existing Certificate** if the signing key is missing. A public .cer file alone cannot sign apps. Export the matching development identity from [Xcode’s certificate manager](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates) with a strong, unique password. Transfer the protected .p12 privately, open it with the Store and enter that file’s password. After verification, remove temporary exports and keep the original identity in the Mac’s Keychain. A pending request with no issued certificate must finish before you can import it. Revocation can stop other apps from opening.

The bundled LocSim installer checks its package digest, the signing team, the exact original `com.omega.locsim` identifier and the profile. It does not uninstall an existing copy. A team or identifier conflict stops installation. Keep a backup of important app data.

## Renewals and new versions

In **Settings → Renewal & Updates**, automatic renewal is on by default unless you have previously switched it off. Omega Store checks the earlier expiration of the app and its widget. Each app has a separate retry timer so another app’s failure cannot delay Store renewal. When three days or less remain, it attempts to renew the profiles at launch, on return to the foreground and during system-scheduled background fetch. Enable **Include Other Active Apps** to extend this to other managed apps. **Expiration Alerts** asks permission for reminders three days, one day and six hours before expiry, with recovery guidance at expiry. Use **Renew Omega Store Now** to check the result yourself.

**Check for Updates** reads the official Omega Apps feed. There is no public Store binary yet. For a private build, open **Update from Files**, paste the SHA-256 from a trusted build record, then select the corresponding newer, unsigned Store IPA. The review checks the checksum, version, app, widget, embedded packages and signing requirements. Cancel if you do not trust the publisher. Installing a new build needs a compatible local signing identity and the original team. Standard packages omit the device-specific signed LocSim installer.

## Installing IPAs

Choose **Install on This Device** for a native app or **Use LiveContainer** for a compatible guest. The install sheet estimates the maximum remaining native slots using apps the Store can see. Another installer may already have used some of them. Updates to an existing app reuse its slot. The Store shows no numerical estimate when it cannot determine a limit.

If LiveContainer is missing, choose **Set Up LiveContainer**. After the guest passes inspection, one temporary copy can wait in **Today → LiveContainer** while you install the host. Return and choose **Continue Import** or discard it. The standalone host needs one native slot. Additional compatible guests use storage without requiring their own native slots.

**Today → LiveContainer** can fetch and verify the standalone [official nightly](https://github.com/LiveContainer/LiveContainer/releases/tag/nightly). Complete the host’s own setup before importing guests. Import compatible IPAs from Files, a public link, or an app source. To launch an imported guest directly from the Store, copy the launch URL from LiveContainer’s Add to Home Screen menu and add a shortcut in Omega Store. See the [integration notes](LIVECONTAINER-NOTICE) for host setup, guest storage and compatibility. LocSim stays native because it uses device services. Installing a guest does not confer new iOS entitlements.

**Settings → App Signing & Entitlements** shows possible team capabilities and the embedded Store profile’s permissions. For ordinary IPAs the signer checks each target independently, retaining supported requested claims within that target’s profile. Profiles may differ across extensions. If an extension’s ID is outside the main profile, choose separate profiles. See [Apple’s explanation of profile entitlements](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles).

## Local build

Use Xcode with Icon Composer, the iOS SDK, Python 3 and Git. This copy was built with Xcode 27.2. Keep the existing project name and scheme when invoking Xcode. They are upstream build identifiers. The release app uses `com.omega.store`, and the Loader signs it with a team suffix.

```sh
git submodule update --init --recursive
make omega
```

The make target places `Omega-Store.ipa` and its SHA-256 next to this checkout. Rebuild [Omega Loader](https://github.com/Omega-Omega-Omega/Omega-Loader#readme) whenever this file changes. Its compiled digest must match. The packaging script uses temporary ad-hoc signatures to carry entitlement metadata. Apple development signing happens during installation. Do not run concurrent device and simulator builds in this checkout because the backup helper uses a shared staging directory.

The catalog script reuses the validated local package when present. A fresh clone downloads the pinned [public import-only LocSim release](https://github.com/Omega-Omega-Omega/Omega-LocSim/releases/tag/v3.5.0). An explicit edition change replaces the local package. Use just one of the commands below, followed by `make omega`.

```sh
python3 scripts/omega/catalog.py --public
python3 scripts/omega/catalog.py --ipa /absolute/path/to/omega-locsim-3.5.0-personal-unsigned.ipa
```

The package and edition marker stay outside Git. The known 3.5.0 files are pinned in both the build script and Swift catalog. A copy signed for an individual device fails validation. Personal and public editions use the same LocSim identifier. Replacing one may remove access to features in the other. Keep the personal edition and any installer containing it private. See [StikPair notices](Notices/LocSim/PAIRING-NOTICES.md), [LocSim license](Notices/LocSim/LICENSE) and [map data](Notices/LocSim/ROAD-DATA.md).

## Verification

Run from this folder after staging the desired catalog edition. The simulator check expects a booted disposable iPhone simulator with no existing account or pairing and iOS 17 or later. It installs the Debug build there and exercises navigation without entering credentials.

```sh
./scripts/omega/test-handoff.sh
./scripts/omega/test-catalog.sh
./scripts/omega/test-signing-recovery.sh
./scripts/omega/test-identity-import.sh
python3 scripts/omega/test-certificate-export.py
python3 scripts/omega/verify_package.py ../Omega-Store.ipa
./scripts/omega/test-ui.sh YOUR_SIMULATOR_UDID
```

Use `bash scripts/omega/test-renewal-cycle.sh` for a simulated seven-day schedule. Use `bash scripts/omega/test-update-simulator.sh SIMULATOR_UUID /path/to/Omega-Store.ipa` with a lower-numbered Debug build on a disposable simulator to review a newer build and cancel. The adjacent SHA-256 file is required.

The tests cover synthetic pairing records, store and widget signing boundaries, the refresh cache, catalog corruption, link parsing, and simulator navigation. To test source preview use `omegastore://source?url=<percent-encoded HTTPS URL>`. For a file prompt use `omegastore://install?url=<percent-encoded HTTPS URL>`. Link-based installs require confirmation even when routine confirmations are off. Links cannot request pairing files or signing credentials.

For a device acceptance test, start with Loader, then disconnect USB after it verifies pairing. Sign in on the device, check the connection, refresh the Store, relaunch, and confirm its expiration date. Test a known IPA, an app from a trusted source, and a later renewal with the Mac disconnected. Verify the replacement prompt before using an existing LocSim installation.

## Attribution

Independent fork built December 14, 2026. The original SideStore and AltStore attribution remains in the source, distributed under the [GNU AGPL v3](LICENSE). The inherited release workflows are archived under `.github/upstream-workflows`. No upstream publishing jobs are configured for this fork. The icon sources adapt Omega LocSim’s Ω, grid and curled sheet with original full-size vector illustrations. The original product code and the new user experience are under [AltStore](AltStore/) and [SideStore](SideStore/), including [the Omega catalog and UI](SideStore/Omega/).
