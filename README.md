# DocuSmart - Document Assistant

**Your Documents. One Smart Place.**

DocuSmart is a personal document manager for Android and iOS, built with Flutter. Your documents stay on the device: there is no account, no server and no cloud storage, and documents are never uploaded. Every feature works offline. The only network use is banner ads from Google AdMob on two screens (see [Ads](#ads)).

- [Features](#features)
- [Requirements](#requirements)
- [Set up and run](#set-up-and-run)
- [Tests](#tests)
- [Release builds](#release-builds)
- [Permissions](#permissions)
- [Architecture](#architecture)
- [Packages](#packages)
- [Storage layout](#storage-layout)
- [Backup file format](#backup-file-format)
- [Security design](#security-design)
- [Performance](#performance)
- [Known limitations](#known-limitations)
- [Troubleshooting](TROUBLESHOOTING.md)

## Features

| Area | What it does |
|---|---|
| Home | Library stats, quick actions (Open PDF, Scan, Create PDF, Import, Browse, Vault), Recent, Starred, Recently scanned and Most opened. Search opens from here. |
| Files | Nested folders, import from the system picker, duplicate detection by SHA-256, rename, move, copy, star, share, open in another app, recycle bin with restore. List or grid view, sort and filter, paged lists. |
| Viewer | PDF (pages, search in document, bookmarks, password-protected files, print), images (zoom), text files. Other types show details with "Open with another app". |
| Scanner | Camera scanning (ML Kit on Android, VisionKit on iOS), which finds page edges, crops and straightens. Page editor (reorder, rotate, filters, delete), save as PDF or images. |
| PDF tools | Merge PDF, Split PDF (every page or page ranges such as `1-3, 5`), Organize pages (reorder, rotate, delete), PDF to JPG (150 or 300 dpi), Unlock PDF (when you know the password), Watermark (text, colour, strength, size, diagonal or straight; any language), Page numbers (6 positions, 3 styles, first number, skip a cover page) Sign PDF (draw with a finger, drag onto any page, resize), Compress PDF (three levels; pages are redrawn as JPG images), PDF to Word (text of every page as .docx, using OCR text for scanned pages) and Word to PDF (.docx or .txt, text only; Tamil is shaped correctly). Each tool saves a new file next to the original; the original is never changed. Runs on the device with PDFium. |
| Edit PDF | Add text (any language, black, blue or red, bold), pictures from the library (logos, stamps, photos) and white or black cover boxes to any page. Drag to move, drag the round handle to resize, tap to change or remove. Saves a new "(edited)" copy. |
| PDF to Excel | Finds the rows and columns of tables (bank statements, invoices, reports) from where the words sit on the page, shows a preview, and saves an .xlsx file: one sheet per page or all in one sheet. Amounts such as 24,000 or 1,23,456.50 become numbers you can add up; codes such as 0044 stay text. Scanned pages use OCR text. |
| Understand a PDF | Key points (the most important sentences and key words of a PDF, with page links; copy or save as a text file) and Ask the PDF (type a question; DocuSmart shows the passages that use the same words, with the words highlighted and a link to the page). Runs on the phone, uploads nothing, and only quotes the PDF, so it never makes up an answer. Uses OCR text for scanned pages. |
| Tools | PDF tools, Images to PDF, OCR (text recognition), Backup & restore, Storage. |
| Storage | Phone storage (total, free, used by other apps) and what DocuSmart keeps: imported files, scans, created files, text exports, vault, backups, library data and temporary files. Old temporary files can be cleared. Opens from Home (storage card), Tools or Settings. |
| OCR | English, Tamil, and Tamil + English. Recognised text is searchable and can be exported as a searchable PDF or text. |
| Search | One search across file names, folder names and recognised text, with type and starred filters and recent searches. |
| Vault | PIN-protected, encrypted private files with optional biometric unlock, recovery key, auto-lock and screenshot protection. Vault files never appear in the library, search or recents. |
| Backup | One ZIP file with documents, folders, OCR text, bookmarks, settings and the vault (still encrypted). Restore checks everything first, then adds only what is missing. |
| Settings | Light, dark or system theme; OCR language; vault security options. |

## Requirements

| Tool | Version used |
|---|---|
| Flutter | 3.47.2 (stable) |
| Dart | 3.13.2 |
| Android | minSdk 24 (Android 7.0), targetSdk from Flutter |
| iOS | deployment target 15.0 |
| Xcode | needed for any iOS build (Mac only) |

Why these minimums:

- **Android 24** is required by `cunning_document_scanner` and `flutter_secure_storage`.
- **iOS 15.0** is required by the scanner, Apple Vision OCR and the Swift packages used by the OCR plugin.

## Set up and run

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # only after changing Drift tables
flutter run
```

Swift Package Manager is enabled in `pubspec.yaml`. The project still contains a CocoaPods integration (`ios/Podfile`), so Flutter prints a migration notice on iOS builds. The notice is harmless.

## Tests

```sh
dart format .
flutter analyze
flutter test                     # unit and widget tests
flutter test --coverage          # writes coverage/lcov.info
```

Integration tests need a device or simulator. Run them one file at a time:

```sh
flutter devices
flutter test integration_test/app_flow_test.dart    -d <device-id>
flutter test integration_test/vault_device_test.dart  -d <device-id>
flutter test integration_test/backup_device_test.dart -d <device-id>
flutter test integration_test/ocr_device_test.dart    -d <device-id>
flutter test integration_test/pdf_tools_device_test.dart -d <device-id>
```

| Suite | What it covers |
|---|---|
| `test/features/**` | Repositories (files, folders, search, OCR, vault, backup), BLoCs, encryption, backup format and validation |
| `test/widget/app_test.dart` | Main screens and journeys with fakes for the picker, scanner and OCR engine, plus layout at 2x text on a 360 dp phone in light and dark themes |
| `test/performance/large_library_test.dart` | 5,000 documents, 200 folders and 6,000 OCR pages: times the Home, list and search queries |
| `integration_test/app_flow_test.dart` | The real app on a device: import, Open PDF, scan to PDF, search, vault lock/unlock, backup and restore |
| `test/features/pdf_tools/pdfium_stamp_test.dart` | The real PDFium engine (from pdfium_dart's native asset, offline) and Flutter renderer: checks pixel by pixel where watermarks, page numbers (also on rotated pages) and signatures land |
| `integration_test/*_device_test.dart` | Native pieces: AES-GCM and Argon2id speed, free-space channel, real OCR engines, real PDFium merge/organize/JPG/unlock (with a password-protected sample PDF) |

The system file picker, camera scanner and save dialog cannot be driven by a test. The integration tests replace those three with stand-ins; everything else is real.

## Design and motion

- One theme in `lib/core/theme/app_theme.dart`: Material 3 with the brand blue (`#3056D3`), bolder headings, rounded shapes and pill-shaped buttons, in light and dark. Accent colours and the Home gradient are in `AppPalette`.
- Motion uses Flutter's built-in animations only (`lib/shared/widgets/motion.dart`): content eases in when a screen opens, tabs fade when you switch, tiles shrink slightly when pressed and counts animate when they change. Page transitions follow each platform (Android fade-forward, iOS slide).
- When the phone's "reduce motion" setting is on, these animations are switched off.

## App icon and splash screen

The logo (a document with a magnifying glass, on DocuSmart blue `#3056D3`) is drawn by a script, so it can be changed and regenerated without a design tool:

```sh
dart run tool/generate_brand_assets.dart   # writes the source images to branding/
dart run flutter_launcher_icons            # Android and iOS app icons
dart run flutter_native_splash:create      # native splash screens
```

- Android 8+ gets an adaptive icon, and Android 13+ a themed (monochrome) icon.
- The splash screen shows the logo on white, or on dark grey in dark mode. Android 12+ uses the system splash, with the logo in a blue circle.
- Both packages are MIT-licensed dev dependencies: they run only on your computer and add nothing to the app.

## Release builds

### Android

1. The application ID is `com.nap.docusmart` (`namespace` and `applicationId` in `android/app/build.gradle.kts`, with `MainActivity.kt` in the matching package folder). The iOS bundle identifier is the same.
2. Create an upload keystore once, and keep it safe (you cannot update the app on Play without it):

   ```sh
   keytool -genkey -v -keystore ~/docusmart-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

3. Create `android/key.properties`. Git already ignores it; never commit it:

   ```properties
   storePassword=<password>
   keyPassword=<password>
   keyAlias=upload
   storeFile=/Users/<you>/docusmart-upload.jks
   ```

4. Build:

   ```sh
   flutter build appbundle --release              # for Google Play
   flutter build apk --release --split-per-abi    # for installing directly
   ```

Without `key.properties`, release builds are signed with the **debug key**. That is fine for installing on your own phone, but Google Play rejects it. Gradle logs a warning when this happens.

Sizes measured with the debug key, Flutter 3.47.2:

| Output | Size |
|---|---|
| `app-release.aab` | 112.9 MB (Play delivers a smaller per-device split from it) |
| `app-arm64-v8a-release.apk` | 62.1 MB |
| `app-armeabi-v7a-release.apk` | 49.4 MB |
| `app-x86_64-release.apk` | 62.3 MB |

Most of the size comes from the OCR engines (ML Kit Latin model, Tesseract with English and Tamil data) and PDFium.

Release builds use R8 code shrinking. The OCR plugin ships keep rules for Tesseract in `packages/docusmart_ocr/android/consumer-rules.pro`, because Tesseract's native code looks up Java members by name.

### iOS

```sh
flutter build ios --release            # needs a signing team set in Xcode
flutter build ipa --release            # App Store / TestFlight (paid account)
```

An unsigned release build (`flutter build ios --release --no-codesign`) produces `Runner.app` at 46.9 MB, including the English and Tamil Tesseract data. The build needs about 3 GB of free disk space.

Open `ios/Runner.xcworkspace` in Xcode, select the Runner target, then **Signing & Capabilities**. Choose your team and a unique bundle identifier.

#### Signing with a free Apple ID (Personal Team)

- Apps you install expire after **7 days**. Reconnect the phone and run again to reinstall.
- At most **3 apps** signed this way can be installed on a device at once.
- At most **10 App IDs** can be created per 7 days.
- No App Store, TestFlight or ad-hoc distribution: you can only install on devices connected to your Mac.
- On the phone, enable **Settings > Privacy & Security > Developer Mode** (iOS 16 and later). Then trust your certificate under **Settings > General > VPN & Device Management**.
- DocuSmart uses no capability that needs a paid account. Face ID, the camera, the keychain and file export all work.

Publishing to the App Store needs the Apple Developer Program, which has a yearly fee.

## Permissions

| Platform | Permission | Why |
|---|---|---|
| Android | `USE_BIOMETRIC` | Optional fingerprint or face unlock for the vault (Android 9+) |
| Android | `INTERNET`, `ACCESS_NETWORK_STATE` | Banner ads only |
| Android | `AD_ID`, `ACCESS_ADSERVICES_*`, `WAKE_LOCK`, `FOREGROUND_SERVICE` | Added by the Google Mobile Ads SDK |
| Android | Camera | Requested by the system scanner itself, only while scanning |
| iOS | `NSCameraUsageDescription` | Scanning paper documents |
| iOS | `NSFaceIDUsageDescription` | Optional Face ID unlock for the vault |

Storage permissions are not needed. The system picker grants access only to the files the user picks, and files are copied into app-private storage.

Some plugins add permissions the app does not need. These are removed in `android/app/src/main/AndroidManifest.xml` with `tools:node="remove"`:

- `INTERNET` and `ACCESS_NETWORK_STATE` (from ML Kit's usage logging)
- `READ_EXTERNAL_STORAGE` and `READ_MEDIA_*` (from `open_filex`)

Debug builds still have `INTERNET`, because Flutter needs it for hot reload.

## Architecture

The code is organised by feature, with clean-architecture layers in each feature:

```
lib/
  core/        database (Drift), DI (get_it), errors, routing (go_router),
               security (vault session, crypto), services, theme, utils
  features/
    <feature>/
      domain/        models and repository interfaces (pure Dart)
      data/          repository implementations, platform services
      presentation/  BLoCs and screens
  shared/      widgets, models and extensions used by several features
packages/
  docusmart_ocr/   local plugin: ML Kit / Apple Vision / Tesseract
```

- **State:** `flutter_bloc`. Each event uses a `bloc_concurrency` transformer (droppable, sequential or restartable). Widgets never call the database or files directly.
- **Errors:** repositories return `Result<T>` (`Ok` or `Err(AppFailure)`). `ErrorMapper.guard` turns every exception into a user-facing failure, so nothing goes unhandled.
- **Logging:** `AppLogger` logs fixed messages and the error type only. It never logs document content, file paths, PINs or keys.
- **Heavy work** runs off the UI thread:
  - ZIP packing and checking, PDF building and image filters run in isolates.
  - The storage-usage walk runs in an isolate.
  - Encryption runs in native code (AES-GCM) or a background isolate (Argon2id).
- **Long jobs** (import, backup, OCR, PDF creation, PDF tools) show progress and can be cancelled. A cancelled PDF tool saves nothing; a page PDFium is already drawing finishes first. Restore cannot be stopped once it starts writing, so the library is never left half restored. Temporary files are cleaned when a job ends and at start-up.

## Packages

All packages are free and open source. No paid or conditionally licensed packages are used (no Syncfusion).

| Package | Version | Licence | Used for |
|---|---|---|---|
| flutter_bloc / bloc_concurrency | 9.1.2 / 0.3.1 | MIT | State management |
| equatable | 3.0.0 | MIT | Value equality |
| get_it | 9.3.0 | MIT | Dependency injection |
| go_router | 18.2.0 | BSD-3 | Navigation |
| drift / drift_flutter | 2.36.0 / 0.3.1 | MIT | SQLite database with FTS5 search |
| shared_preferences | 2.5.6 | BSD-3 | Small settings |
| path_provider / path | 2.1.6 / 1.9.1 | BSD-3 | App folders |
| file_picker | 13.6.1 | MIT | Import, Android backup save |
| cunning_document_scanner | 3.1.0 | MIT | Camera scanning |
| image | 4.13.1 | MIT | Page filters, rotation, crop |
| pdf | 3.13.1 | Apache-2.0 | Creating PDFs |
| pdfrx | 2.13.1 | MIT (PDFium: BSD-3/Apache-2.0) | Viewing PDFs, reading pages for OCR |
| xml | 7.1.0 | MIT | Reading .docx text (Word to PDF); .docx files are written with `archive` |
| pdfium_dart (+ ffi) | 0.4.3 (2.2.0) | MIT (BSD-3) | Drawing watermarks, page numbers and signatures with raw PDFium calls; already part of pdfrx, run on its PDFium worker |
| printing | 5.15.1 | Apache-2.0 | System print dialog |
| share_plus | 13.3.1 | BSD-3 | Share sheet |
| open_filex | 5.0.0 | BSD-3 | Open with another app |
| mime | 2.1.0 | BSD-3 | File type detection |
| crypto | 3.0.8 | BSD-3 | SHA-256 checksums |
| cryptography / cryptography_flutter | 2.9.0 / 2.3.4 | Apache-2.0 | Argon2id, AES-GCM (native) |
| flutter_secure_storage | 11.2.0 | BSD-3 | Biometric-protected vault key |
| archive | 4.7.1 | MIT | Backup ZIP files |
| logger | 2.8.0 | MIT | Debug logging |
| Google ML Kit Text Recognition (Android) | 16.0.1 | Free ML Kit terms, on-device | English OCR |
| Apple Vision (iOS) | system | part of iOS | English OCR |
| Tesseract4Android | 4.9.0 | Apache-2.0 | Tamil OCR on Android |
| SwiftyTesseract | 4.0.1 | MIT | Tamil OCR on iOS |

Notes:

- `cryptography_flutter` still applies the Kotlin Gradle Plugin. Flutter warns that future versions will refuse such plugins. If that happens, update the package or replace it with the pure-Dart `cryptography` AES-GCM, which is slower.
- SwiftyTesseract is archived upstream. It works today, but will get no fixes.
- The `printing` package mentions CupertinoIcons in its font list, which causes a harmless build warning about icon fonts.

## Storage layout

Everything lives in the app's private documents folder:

```
DocuSmart/
  Documents/   imported files
  Scanned/     scans saved as PDF or images
  Converted/   PDFs created from images and OCR exports
  Exports/     files prepared for sharing
  Backups/     temporary work folders for backup and restore
  Vault/       encrypted vault files (*.dsv) and vault.json
```

- Stored files get random names; display names live only in the database.
- The folder is excluded from iCloud backup on iOS, and Android cloud backup is turned off.
- Deleting the app deletes everything. Users should make a DocuSmart backup first.
- The Storage screen measures these folders, the database folder and the temporary folder in a background isolate. Phone total and free space come from a small platform channel (`StatFs` on Android, `volumeTotalCapacity` / `volumeAvailableCapacityForImportantUsage` on iOS). "Clear temporary files" removes only items older than 10 minutes, so work in progress is never deleted.
- Library thumbnails (page 1 of a PDF, or a picture, at most 192 px) are kept as PNG files in `thumbnails/` inside the app's cache folder, named by the file's SHA-256. At most two are drawn at once, on demand, as rows scroll into view. They are removed when their file leaves the library (permanent delete, emptied recycle bin, or a move into the vault). The system may clear the cache folder at any time; thumbnails are then drawn again.

## Backup file format

A backup is one ZIP file named `DocuSmart-backup-YYYY-MM-DD-HHmm.zip`:

```
manifest.json        format "docusmart-backup", formatVersion 1, createdAt,
                     counts, and every file's path, size and SHA-256
data/library.json    folders, documents, bookmarks, history, OCR text
data/settings.json   app settings (theme, OCR language, Files view and sort)
files/<name>         document files
vault/vault.json     vault configuration (no PIN, no plain keys)
vault/<id>.dsv       vault files, still encrypted
```

Restore works in two steps:

1. **Check:** every entry is extracted to a staging folder and its SHA-256 is verified. Paths outside the allowed layout are refused, which blocks path traversal.
2. **Merge (add only):**
   - Documents already in the library (same checksum) are skipped.
   - Folders are merged by name.
   - Clashing names get " (1)".
   - Everything is added in one transaction, and if anything fails the restore is rolled back.

Vault files are restored only if the device has no vault, or has the same vault. Backups from newer app versions are refused with a clear message.

## Ads

DocuSmart shows a 320 × 50 banner from Google AdMob (`google_mobile_ads`, Apache-2.0) in **two places: the bottom of Home and the bottom of Tools**. No other screen shows ads: never the viewer, vault, scanner, OCR or backup screens.

- Code: `lib/core/ads/ad_service.dart` (consent, SDK start-up, banner loading), `lib/shared/ads/` (BLoC logic), `lib/shared/widgets/banner_ad_slot.dart` (the slot).
- Consent: Google's User Messaging Platform asks for consent where the law requires it (EEA, UK, Switzerland), before any ad is requested. When required, Settings shows **Ad privacy choices** to change it later. Configure the consent message in your AdMob account under Privacy & messaging.
- iOS does not show the App Tracking Transparency prompt, so Google serves ads without the IDFA.
- When there is no ad (offline, no consent, no fill) the slot takes no space.
- Ads never receive document names, content or search text.

### The app uses Google's TEST IDs

They show "Test ad" banners and earn nothing. Before publishing, replace all four with the IDs from your AdMob account:

| Where | Test value |
|---|---|
| `android/app/src/main/AndroidManifest.xml`, `com.google.android.gms.ads.APPLICATION_ID` | `ca-app-pub-3940256099942544~3347511713` |
| `ios/Runner/Info.plist`, `GADApplicationIdentifier` | `ca-app-pub-3940256099942544~1458002511` |
| `lib/core/ads/ad_service.dart`, `AdUnitIds.android` (home, tools) | `ca-app-pub-3940256099942544/9214589741` |
| `lib/core/ads/ad_service.dart`, `AdUnitIds.ios` (home, tools) | `ca-app-pub-3940256099942544/2435281174` |

Never click your own live ads; test on a device with test IDs or registered test devices.

### Before publishing with ads

- Publish a privacy policy that mentions AdMob and the advertising ID, and link it in the store listings.
- Google Play: declare **Contains ads**, and in Data safety declare the device or other IDs collected by the Google Mobile Ads SDK.
- App Store: in App Privacy, declare the data used by the Google Mobile Ads SDK (see Google's guidance for the SDK version you ship).

## Security design

- **Keys:** the vault's random 256-bit data key is wrapped twice: by a key derived from the PIN, and by one derived from the recovery key. Both are derived with Argon2id (47 MiB memory, 2 passes).
- **Files:** each file is encrypted with AES-256-GCM in 1 MiB chunks (format DSV1). File names and types are encrypted too.
- **Wrong PINs:** after 5 wrong attempts there is a growing delay. The counter is stored with the vault configuration.
- **Biometrics** (optional): the data key is also stored in the platform keystore or keychain behind a biometric prompt (`flutter_secure_storage`). The PIN always works.
- **Auto-lock:** the vault locks after 2 minutes without activity and whenever the app goes to the background. Keys are wiped from memory on lock.
- **Screenshots:** on vault screens they are blocked on Android (`FLAG_SECURE`). On iOS the app-switcher snapshot is covered.
- **Backups:**
  - Library documents in a backup are **not** encrypted. The app warns about this before saving.
  - Vault files stay encrypted in the backup.
- **Losing both the PIN and the recovery key** makes the vault unrecoverable by design. The only option is to erase it.

## Performance

Measured by `test/performance/large_library_test.dart` on a MacBook (Apple silicon) with 5,000 documents, 200 folders and 6,000 OCR pages:

| Operation | Time |
|---|---|
| Home dashboard (stats and 4 sections) | 67 ms |
| Storage usage over 5,000 files (background isolate) | 38 ms |
| Files list, first page, any sort | 3–11 ms |
| Files list, page 20 | 2 ms |
| Search (names and OCR text) | 3–21 ms |

On the iOS simulator (`app_flow_test.dart`): start-up 1.0 s, import 0.6 s, Open PDF 1.2 s, vault unlock with Argon2id 0.6 s, backup 1.5 s, restore 1.4 s.

Phones are slower than a Mac, so treat these as relative numbers.

## Known limitations

- **Mixed Tamil and English on the same line:** OCR of such lines is unreliable. Tesseract often drops or garbles English words inside Tamil lines. Pages with separate Tamil and English lines work better.
- **Biometric unlock on Android** needs Android 9 (API 28) or later. On Android 7–8 the vault uses the PIN only.
- **Backups are not encrypted** (vault files excepted). Store backup files somewhere safe.
- **Office files** (Word, Excel, PowerPoint) are not previewed inside the app. DocuSmart shows their details and opens them in another app.
- **Thumbnails** are made only for PDFs (page 1) and pictures. Office and text files keep their file-type icon. Password-protected PDFs show the icon too. Vault files never get a thumbnail.
- **PDF tools not included:** Protect PDF (adding a password) needs a PDF encryption writer; the only maintained Flutter option (Syncfusion) is conditionally licensed, so it is left out. A written (generative) AI summary and chat would need a cloud AI service, which breaks the "never upload" rule, so Key points and Ask the PDF use offline word statistics instead. Changing the PDF's own text is not built (Edit PDF adds things on top of pages).
- **PDF to Word and Word to PDF keep text only:** lines, paragraphs, tabs and page breaks; not layout, tables, pictures or fonts. Old binary .doc files are refused (save as .docx first).
- **Key points and Ask the PDF match words, not meaning.** Key points picks existing sentences (it does not rewrite them). Ask the PDF finds passages that use the words of the question, with simple word endings matched ("invoices" finds "invoice"). It does not know synonyms: "dog" does not find "pets". When only part of the question's words are found, the answer is labelled "Partly matches". Scanned PDFs need Text recognition (OCR) first.
- **Edit PDF adds on top; it does not change existing text.** Added text is drawn as a picture (so Tamil is shaped correctly), which means it cannot be selected or searched in the copy. **Cover boxes are not secure redaction:** they hide content on screen and in print, but the text under them stays in the file and can still be copied, searched or recovered. Up to 20 items can be added at a time; pictures are scaled to at most 1600 pixels on their longest side.
- **PDF to Excel rebuilds tables from word positions,** so it works best on PDFs made by a computer. Merged cells, colours and borders are not kept; a cell that wraps onto a second line is joined back only when the line is closer than the usual row spacing. Scanned pages have no word positions, so their recognised text is split into cells only at tabs or wide spaces. Pages turned a quarter (rotated in the PDF) have not been tested yet.
- **Compress PDF** redraws pages as JPG images, so text in the compressed copy cannot be selected or searched and links and form fields are lost. If the copy would not be at least 10% smaller, nothing is saved.
- **Watermark, page numbers and signatures** are drawn on top of the pages of a copy. The watermark and signature are images (so any script works); page numbers are real text in Helvetica. A signature drawn this way is a picture of a signature, not a certified digital signature.
- **Unlock PDF** needs the PDF's password; DocuSmart cannot remove a password it does not know.
- **Not yet tested on a physical Android device or the Android emulator:** the Android scanner, SAF save dialog, `FLAG_SECURE`, biometrics and R8 release behaviour.
