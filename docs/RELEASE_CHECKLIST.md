# Cuadra native: release checklist

State on 2026-12-19, build from `main`.

## Already in the repo
- Bundle id `com.techconnectdr.cuadra`, widget `com.techconnectdr.cuadra.widget`, `ITSAppUsesNonExemptEncryption` false.
- Privacy manifest `Sources/PrivacyInfo.xcprivacy` (email, name, user id, financial info, photos, crash, performance, product interaction; UserDefaults reason CA92.1; no tracking).
- Usage strings: Face ID, microphone, speech recognition.
- In-app account deletion (Settings, Eliminar cuenta).
- Unit tests run on every push (Test iOS native).

## Needs you
1. Apple Developer team id in `project.yml` (`DEVELOPMENT_TEAM`) and signing for the app and the widget.
2. App Store Connect record for `com.techconnectdr.cuadra`, plus the App Group id the entitlements use.
3. Privacy policy and support URLs (the store form requires both).
4. Raise `CURRENT_PROJECT_VERSION` for every upload. `MARKETING_VERSION` is 1.0.
5. Store screenshots (the screenshot workflow produces simulator shots to start from) and the privacy nutrition answers matching the manifest above.
6. Apply the Supabase migrations in `supabase/migrations` to the production project, then test sign-up, sync and delete-account against it.

## Test on a device before submitting
Face ID prompts and the lock grace period, Back Tap and Apple Pay shortcuts, notifications (budget alerts, month summary, reminders), widgets, VoiceOver, bank file import with a real statement from your bank, shared spaces with two accounts.
