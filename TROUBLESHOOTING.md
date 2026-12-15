# DocuSmart troubleshooting

Problems you may meet when building, testing or using DocuSmart, with fixes. See the [README](README.md) for setup and design.

- [Building](#building)
- [iOS signing and installing](#ios-signing-and-installing)
- [Android devices and emulator](#android-devices-and-emulator)
- [Tests](#tests)
- [Using the app](#using-the-app)

## Building

**"Your project still has CocoaPods integration" on iOS builds**
This is a notice, not an error. The plugins are Swift packages, and `ios/Podfile` is still present. Builds work. Migrating means `pod deintegrate` and removing the Pods includes from `ios/Flutter/*.xcconfig`. Retest the iOS build afterwards.

**"Your app uses plugins that apply Kotlin Gradle Plugin (KGP): cryptography_flutter"**
This is a warning today. If a future Flutter release turns it into an error, update `cryptography_flutter`. If no fixed version exists, remove it, and change `VaultCrypto(aes: FlutterAesGcm.with256bits())` in `lib/core/di/injection.dart` to `VaultCrypto()`. That uses the pure-Dart AES-GCM from `cryptography`, which produces the same file format but is slower for large vault files.

**"Expected to find fonts for (packages/cupertino_icons/CupertinoIcons ...)"**
This is harmless. The `printing` package mentions CupertinoIcons in its font list, but no DocuSmart screen uses Cupertino icons.

**Gradle cannot download `cz.adaptech.tesseract4android`**
Tesseract4Android comes from JitPack (`https://jitpack.io`), which the OCR plugin adds only for that group. Check the network connection, then run `flutter build apk` again. JitPack sometimes needs a second try while it rebuilds an artifact.

**Build fails with "No space left on device" or a vague "Encountered error while building"**
Android and iOS release builds each need roughly 3 GB of free disk. Free space by deleting only regenerable outputs:

```sh
flutter clean                      # deletes build/ and .dart_tool/
rm -rf ~/Library/Developer/Xcode/DerivedData/Runner-*   # only the DocuSmart one if you have other apps
```

In Xcode, **Settings > Locations > Derived Data** shows which folder belongs to which project.

**After changing a Drift table: "The getter ... isn't defined"**
Regenerate the database code with `dart run build_runner build --delete-conflicting-outputs`. If you changed the schema, add a migration step in `lib/core/database/app_database.dart` and bump `schemaVersion`.

**Release APK is signed with the debug key**
`android/key.properties` is missing or in the wrong place: it must be at `android/key.properties`, not `android/app/`. Gradle logs a warning in this case. See "Release builds" in the README.

## iOS signing and installing

**"Signing for Runner requires a development team"**
Open `ios/Runner.xcworkspace` in Xcode. Select **Runner > Signing & Capabilities**, choose your team (a free Apple ID works) and set a unique bundle identifier.

**"Untrusted Developer" when opening the app on the iPhone**
On the phone, open **Settings > General > VPN & Device Management**, select your Apple ID and tap **Trust**.

**"Developer Mode is required"**
On iOS 16 and later, enable **Settings > Privacy & Security > Developer Mode**, then restart the phone.

**The app stops opening after a week**
Apps signed with a free Apple ID expire after 7 days. Connect the phone and run `flutter run --release` again. Your documents stay, because the app is updated rather than reinstalled, as long as the bundle identifier is unchanged.

**"Maximum number of apps for free development profiles"**
A free Apple ID allows 3 such apps on a device at once. Delete one of the other developer-installed apps.

## Android devices and emulator

**The emulator stays "offline" in `flutter devices`**
In Android Studio's Device Manager, cold boot the emulator (**⋮ > Cold Boot Now**). If it still fails, wipe its data, which deletes that emulator's contents. Also check that the Mac has at least 10 GB free. A physical phone with **USB debugging** enabled (Developer options) is usually more reliable.

**"INSTALL_FAILED_UPDATE_INCOMPATIBLE"**
The installed app was signed with a different key (for example, debug versus release). Uninstall DocuSmart first. Make a DocuSmart backup before you do, because uninstalling deletes the app's documents.

## Tests

**Widget tests hang or time out waiting for text**
Real file and database work does not run on the widget-test fake clock. Wrap waits in `tester.runAsync`, as `pumpUntil` in `test/widget/app_test.dart` does.

- Snackbars and route transitions need the clock to move: pump with a duration.
- Remove a snackbar with `ScaffoldMessengerState.removeCurrentSnackBar()` before waiting for the next message.

**A finder cannot find a widget that is on the screen in the app**
Lists build lazily, so a widget below the fold does not exist yet. Use `tester.ensureVisible` or `scrollUntilVisible`. Remember that text fields contain their own `Scrollable`.

**Widget tests cannot open a PDF**
PDFium is a native library, and host tests do not have it. PDF rendering is covered by `integration_test/app_flow_test.dart` on a device or simulator.

**"WARNING (drift): It looks like you've created the database class multiple times"**
Tests that simulate two devices set `driftRuntimeOptions.dontWarnAboutMultipleDatabases = true`. In the app itself, one database is created by DI.

**Integration tests: run one file at a time**
Use `flutter test integration_test/<file>.dart -d <device-id>`. Running the whole folder builds and installs the app once per file.

## Using the app

### Importing and opening

| Message or symptom | What to do |
|---|---|
| "The file picker could not be opened." | Restart the app. On Android, check that a Files app is installed and enabled. |
| "This file is already in DocuSmart" | A file with exactly the same content exists. Choose **Skip duplicates** or **Import anyway**. With Open PDF, the existing copy opens. |
| "This file is not a valid PDF." (Open PDF) | The picked file is not a PDF. Use **Import** for other file types. |
| "There is not enough free storage on this device." | Free space on the phone and try again. Imports copy each file into DocuSmart. |
| "This PDF is protected. Enter its password to open it." | Enter the PDF's password. DocuSmart does not store it. |
| "No app on this device can open this file." | Install an app for that file type (for example an office suite), then use **Open with another app** again. |

### Scanning

| Message or symptom | What to do |
|---|---|
| "Camera access is turned off for DocuSmart..." | Allow camera access in the phone's Settings, under DocuSmart. You can also choose **Choose images instead**. |
| "The scanner is not available on this device." | On Android the scanner needs Google Play services (a simpler camera screen is used without them). Use **Choose images instead** for photos you already have. |

### Text recognition (OCR)

| Message or symptom | What to do |
|---|---|
| Tamil text comes out wrong | Choose **Tamil** (not English) before recognising. Use a sharp, well-lit, straight scan. |
| English words inside Tamil lines are garbled | This is a known limitation of Tamil + English on the same line. Recognise the page twice, once in each language, or retype the few words. |
| "The language data for text recognition is missing." | The Tamil data could not be copied on first use. This usually means low storage. Free space, then try again. |
| "This PDF is password-protected. Text recognition cannot open it." | Open the PDF in the viewer first, or recognise an unprotected copy. |
| The first Tamil recognition is slow | The language data is prepared on first use. Later runs are faster. |

### Vault

| Message or symptom | What to do |
|---|---|
| Forgot the PIN | On the lock screen, tap **Forgot PIN? Use recovery key**, then enter the recovery key and a new PIN. |
| Lost both the PIN and the recovery key | The vault cannot be opened, by design. **More options > Lost both? Erase vault** deletes it. |
| "Too many wrong attempts. Try again in m:ss." | Wait for the countdown. The delay grows with each further wrong attempt. |
| "Biometric unlock is not available on this device." | The phone has no fingerprint or face unlock set up, or (Android) is older than Android 9. Use the PIN. |
| Biometric unlock stops working after changing fingerprints or Face ID | Unlock with the PIN, then turn biometric unlock off and on again in the vault settings. |
| The vault locked by itself | It locks after 2 minutes without activity and whenever DocuSmart goes to the background. This is intended. |
| Screenshots of the vault are black (Android) | This is intended: vault screens block screenshots and screen recording. |

### Backup and restore

| Message or symptom | What to do |
|---|---|
| "Backup not saved." | The save dialog was closed without choosing a place. Run the backup again. |
| "Not enough free space on this device..." | A backup needs room for a temporary copy of the ZIP. Free space and try again. |
| "This file is not a DocuSmart backup." | Pick the `DocuSmart-backup-....zip` file itself. Some cloud apps rename or re-zip files. |
| "This backup is damaged or incomplete. Nothing was restored." | The file changed after it was made (for example, an interrupted download). Copy it again from where you saved it. |
| "This backup was made by a newer version of DocuSmart..." | Update DocuSmart on this device, then restore. |
| Restore finished but nothing new appeared | Every document in the backup was already in the library. Restore only adds what is missing, and the summary says how many were skipped. |
| Vault files were "not restored because this device has a different vault" | This device has its own vault. To restore the old vault, erase this device's vault first (its files will be lost), then restore. Afterwards, use the old vault's PIN. |

### PDF tools and storage

| Message or symptom | What to do |
|---|---|
| "No PDFs yet" in a PDF tool | The tools work on PDFs in the library. Import, scan or create a PDF first. Files in the vault or recycle bin are not listed. |
| "This PDF is password-protected. Use Unlock PDF first." | Merge, Split, Organize and PDF to JPG need an unlocked PDF. Use Unlock PDF with the password, then use the unlocked copy. |
| "That password is not correct." | Check the password (it is case-sensitive). DocuSmart cannot unlock a PDF without its password. |
| "This PDF has only N pages." / "goes backwards" | Page ranges use page numbers from 1, like `1-3, 5`. Write ranges low to high (`2-4`, not `4-2`). |
| "This file could not be read" for a PDF | The PDF is damaged or not really a PDF. Open it in the viewer to check. |
| PDF to JPG is slow or the images are large | High quality is 300 dpi. Choose Standard (150 dpi) for smaller files. |
| The new file is not in the expected folder | Results are saved in the same folder as the (first) original PDF. Look there, or use search. |
| "Enter the watermark text." | Type the text, or tap one of the suggestions such as DRAFT. |
| The watermark looks too faint or too strong | Change Strength (10–60%) and save again; the original is unchanged. |
| Page numbers are hard to see | They are small dark text near the edge, like a printed book. On dark pages choose a top position or another corner. |
| "This PDF has only one page to number." | "No number on the first page" needs at least two pages. Turn it off. |
| "Next: place signature" is greyed out | Draw in the white box first. Start inside the box, away from the left screen edge (iPhone uses that edge to go back). |
| The signature is on the wrong page | Use the arrows above the page preview to choose the page before saving. |
| "This PDF has no text to convert." (PDF to Word) | The PDF is a scan. Open it, run Text recognition (OCR), then convert again; the recognised text is used. |
| The Word file has no tables, pictures or formatting | PDF to Word keeps text only. |
| "Old .doc files cannot be converted." | Open the file in Word or Google Docs, save it as .docx, import it, and convert again. |
| "No Word files yet" in Word to PDF | Import a .docx or .txt file first. |
| "This PDF is already compact..." | Its pages are already small (often text-only PDFs). Compressing would make it larger, so nothing was saved. |
| Text in the compressed PDF cannot be selected | Expected: Compress redraws pages as pictures. Keep the original for copying text. |
| "This PDF has no text. Use Text recognition (OCR) on it first." | Key points and Ask the PDF read the PDF's text. For a scan, open it, run Text recognition (OCR), then try again. |
| Key points look odd or repeat headings | They are chosen from the PDF's own sentences by word statistics. Short PDFs or PDFs made of tables and lists give weaker results. |
| "Partly matches" or "No passage in this PDF uses those words" | Ask the PDF matches words, not meaning. Use words the document itself would use (for example "pets" instead of "dog", "deposit" instead of "advance"). |
| "Use a few words that could appear in the PDF." | The question had only common words such as "what" or "is". Add the key word, for example "rent" or "deadline". |
| "No pictures in your library yet" (Edit PDF) | Edit PDF adds pictures from the library. Import the photo, logo or stamp in Files first. |
| "This picture could not be read." | The file is damaged or in a format the phone cannot open. Save it as JPG or PNG and import it again. |
| Hidden text can still be copied after a cover box | Expected: a cover box only hides content visually. To truly remove private details, use a tool that does secure redaction, or print to paper and scan the copy. |
| Text added with Edit PDF cannot be selected | Added text is a picture so every language looks right. The PDF's own text is unchanged. |
| "Add up to 20 items at a time." | Save the copy, then open Edit PDF on the new copy to add more. |
| PDF to Excel puts everything in column A | The page has no table layout the app can see (plain text), or it is a scan. The message "No columns were found" says so. For scans, run OCR first; columns are then split only at wide spaces. |
| Two columns ended up in one (PDF to Excel) | A long cell crossing into the next column can join them. Check the preview before saving; edit the sheet afterwards if needed. |
| An amount stayed as text in Excel | Values with letters, spaces or leading zeros (account numbers, codes) are kept as text on purpose, so nothing is changed. |
| Storage shows no phone totals | The platform did not report them. DocuSmart's own usage is still shown. |
| "There were no old temporary files to clear." | Only temporary files older than 10 minutes are cleared, so a running task is never broken. |

## Ads

| Problem | Cause and fix |
|---|---|
| No banner on Home or Tools | Normal when offline, when consent was refused or not yet given, or when Google has no ad to show. The slot then takes no space. Check the device is online and wait a few seconds. |
| Banner says "Test ad" | The app still uses Google's test IDs. Replace them with your AdMob IDs (README, "Ads"). |
| App crashes at start with a missing AdMob App ID | `APPLICATION_ID` in `AndroidManifest.xml` or `GADApplicationIdentifier` in `Info.plist` was removed or mistyped. |
| Consent form never appears | It only appears where the law requires it, and only after you create a consent message in AdMob (Privacy & messaging). |
| Real ads show "no fill" for days after publishing | New AdMob accounts and apps need review and some traffic before ads are served. |
