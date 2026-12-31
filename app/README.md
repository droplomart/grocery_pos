# Tariq Hussan POS (Android app)

Flutter POS app for Tariq Hussan Grocery, Sajja, Sharjah.
Package: `com.droplomart.grocerypos`. UI in Bangla, big buttons.
API base: `https://grocery.droplomart.com/pos/api`
(see `../backend/` for the PHP API). No PIN or secret is in the code;
login is by shop PIN, the session token is kept in SharedPreferences.

## Features

- PIN login / logout, PIN change in Settings
- বিল: product grid with always-visible − quantity + steppers,
  photo tap opens full product details, barcode scan (number only —
  known product goes to the bill, unknown opens the new-product form
  with the barcode filled), discount % or AED, cash/change,
  checkout on the server, tax-invoice receipt with share button
- Product: search, add/edit form with main photo (background made
  white on the phone) plus front/back label photos (camera or
  gallery); front+back photos call `photo_details.php` to fill
  name/category/description/expiry, with an honest message when the
  server AI is not configured
- মেয়াদ: expired / within 7 days / within 30 days groups, tab badge,
  local notifications 30 and 7 days before expiry at 09:00
  Asia/Dubai
- বিক্রি: server sales list, tap to see the receipt again
- Offline: clear Bangla message, last product list shown from cache.
  Offline billing is NOT in v1 — checkout needs internet.

## Build

Flutter 3.35.7, Java 17. CI (`.github/workflows/build-apk.yml` in the
repo root) runs pub get, analyze, builds a release arm64 APK, then an
x64 debug APK for the emulator launch smoke test (install, launch,
process alive, no FATAL EXCEPTION), and uploads the release APK.

Locally: `flutter pub get && flutter build apk --release
--target-platform android-arm64` (the Gradle wrapper is generated in
CI; locally run `gradle wrapper --gradle-version 8.10.2` inside
`android/` once, or use a Flutter-generated wrapper).

## Signing limit (important)

Release builds are signed with the **debug key** so test APKs install
without a keystore secret. That is fine for installing on the shop
phone, but it is not a Play Store release signature, and a later
properly-signed build will not install over a debug-signed one
(uninstall first). Create a real release keystore before publishing.
