# App Review notes

2026-12-26: 2026.52.1 (3) was rejected under Guideline 2.1, Information Needed (New App Submission).
No bug was reported. Apple asked for a screen recording from a physical device and seven answers,
both as a reply and in the Notes field of App Review Information.

The text below goes in both places. The recording is attached to the reply.
The owner chose a Simulator recording (2026-12-26), and the text says so.

```
1. SCREEN RECORDING
A recording is attached to our reply in App Store Connect. Please note that it was made in the iOS Simulator (iPhone 18 Pro, iOS 27.0), not on a physical device, using a release build of the same source as the submitted build. It starts with launching the app and shows logging, reading a medicine bag, the episode, History, Insights, Settings, an in-app purchase and a paid feature. The medicine bag is a made-up sample, and the purchase uses Xcode's StoreKit testing environment. If you still need a recording from a physical device, please let us know. The app has no accounts, so there is no registration, login or account deletion. Records are private to the device and are never shown to other users, so there is no reporting or blocking.

2. PURPOSE AND AUDIENCE
Mend is a sick-day diary for families: parents, caregivers and adults tracking their own illnesses. When someone is ill it is hard to remember when the fever started, what was taken and when, and how long it lasted. Mend keeps temperatures, symptoms, medicines and notes together as one illness, shows who in the family is sick, and shows how many days of medicine are left.

3. HOW TO USE THE MAIN FEATURES
No login or setup is needed. A profile named "Me" is created on first launch.
- Log: on Today, tap Temperature, Symptoms, Medicine or Note. The first log starts a sick episode.
- Medicine course: on Today, tap "Scan medicine bag". Take a photo, choose one from Photos, or tap "Type it in instead" to continue without a medicine bag. Check the fields, then tap Save.
- Episode: tap the card on Today to see the timeline and temperature chart. Tap "Mark as recovered" to close it.
- History: a calendar of past illnesses for the whole family.
- Family: Settings > Add family member.
- Backup and export: Settings > Your data.
- Purchases: Settings > See Pro features. Restore purchases is on the same screen.
- Apple Health (Pro): Insights > Analyze Apple Health. It reads resting heart rate and heart rate variability only and never writes to Health. It needs past episodes and Health data to show a result.

4. EXTERNAL SERVICES
The app has no server, no third-party SDKs, no analytics, no ads and no AI service. It uses Apple frameworks only: Vision for on-device text recognition of the medicine bag photo, HealthKit (read only), StoreKit for purchases, and WatchConnectivity for the Apple Watch app. The privacy policy and support pages are static web pages.

5. REGIONAL DIFFERENCES
Features are the same in all regions. The app is in English and Korean, and the default temperature unit follows the device's region. Medicine bag reading is designed for the printed bags used by Korean pharmacies; other label styles may need to be typed in, which is always available.

6. REGULATED INDUSTRY AND THIRD-PARTY MATERIAL
Mend is a personal diary. It does not diagnose, treat, or calculate or suggest doses. Bag reading copies what is printed, and the user checks it before saving. Dose reminders use only a minimum interval the user enters. The app states that it is not medical advice. It contains no protected third-party material.

7. IN-APP PURCHASES
Mend Pro is available as Mend Pro Lifetime (one-time purchase) or Mend Pro Yearly (auto-renewable subscription, one year). Both unlock the same features: PDF reports for a doctor visit (one episode, or the last 30, 90 or 365 days) and the Apple Health view of heart rate changes before past illnesses. Logging, family profiles, timers and backups are free.
```
