# Payment Suno (mock)

This is a minimal Flutter app that demonstrates requesting "permission" for Google Pay and reading a mock transaction history stream. It prints matched payments (by current minute) to the console and shows a toggle button in the top app bar to enable/disable the feature.

Important: Google does not provide a public API to fetch a user's Google Pay transaction history. This project uses a mocked service (`lib/mock_google_pay.dart`) to simulate permission and transactions. To integrate with real payments you must use your payment processor or the platform-specific APIs and follow their privacy/security rules.

Files added:
- `lib/main.dart` - Flutter app UI and logic
- `lib/mock_google_pay.dart` - mock service that emits transactions
- `pubspec.yaml` - project manifest

How to run:

1. Install Flutter and set up your environment: https://flutter.dev/docs/get-started/install
2. From the project root run:

```powershell
flutter pub get
flutter run
```

What it does:
- Tap the Enable switch in the top-right. The app will request a mock permission then start emitting mock transaction batches every 5 seconds.
- If a transaction timestamp matches the current year/month/day/hour/minute it will be printed to the console and listed in the UI.

Next steps to connect real services:
- Use your payment processor's APIs or exportable user statements (if the user consents).
- For Android, you can integrate Google Pay for payments (tokenized) but not arbitrary transaction history.
- Add Firebase only if you want to log matched payments or sync state across devices; the code includes `firebase_core` in `pubspec.yaml` as an example dependency but not configured.
