# FieldOS 1.8.5 (build 30): Play go-live guide

Signed bundle: project files `launch/v1.8.5/fieldos-1.8.5-30.aab` (package
com.mldynamic.fieldos, versionCode 30, signed with the upload key
93:C0:C1:A6:14:D8:2E:C3:29:02:FF:C2:10:F0:9D:D8:18:7E:4D:A4, checked by
`verify_bundle.sh`). SHA-256 values are in `SHA256SUMS` beside it. Same app
code as 1.8.4; production database and functions are already deployed.

Nothing is uploaded yet. Steps 1 to 4 can only be done by the account owner.

## Release notes (paste into Play Console, 500 characters max per language)

en-IN:
```
What's new in 1.8:
- Pre-construction tracker, quality and safety checklists, stage verification
- Site roles see only the tabs they need
- Labour this week card and manpower plan versus actual
- Import workers, suppliers and stock from Excel or CSV
- Professional tax for more states, minimum wage warning, GST place of supply
- Faster on cheap phones and weak networks
- Fixes and security hardening
```
hi-IN:
```
1.8 में नया:
- निर्माण से पहले का ट्रैकर, क्वालिटी और सेफ्टी चेकलिस्ट
- साइट की भूमिका के हिसाब से सिर्फ ज़रूरी टैब
- इस हफ़्ते की मज़दूरी कार्ड, मैनपावर प्लान बनाम असल
- Excel या CSV से मज़दूर, सप्लायर और स्टॉक इम्पोर्ट
- ज़्यादा राज्यों का प्रोफेशनल टैक्स, न्यूनतम मज़दूरी चेतावनी
- सस्ते फ़ोन और कमज़ोर नेटवर्क पर तेज़
```
te-IN:
```
1.8 లో కొత్తవి:
- నిర్మాణానికి ముందు ట్రాకర్, క్వాలిటీ, సేఫ్టీ చెక్‌లిస్టులు
- సైట్ పాత్రకు అవసరమైన ట్యాబ్‌లే కనిపిస్తాయి
- ఈ వారం కూలీ కార్డ్, మ్యాన్‌పవర్ ప్లాన్ vs వాస్తవం
- Excel లేదా CSV నుండి కూలీలు, సప్లయర్లు, స్టాక్ దిగుమతి
- మరిన్ని రాష్ట్రాల ప్రొఫెషనల్ ట్యాక్స్, కనీస వేతన హెచ్చరిక
- చవక ఫోన్లు, బలహీన నెట్‌వర్క్‌లో వేగం
```
Hindi and Telugu lines: have a native speaker read them once.
Store listing text (name, short and full description) is in `docs/store/LISTING.md`.

## Step 1. Upload to closed testing (about 10 minutes)

1. Open https://play.google.com/console and pick FieldOS.
2. Left menu: **Test and release** > **Testing** > **Closed testing**, open your track (Alpha) > **Create new release** (or **Edit release**).
3. Under **App bundles** click **Upload** and choose `fieldos-1.8.5-30.aab` from project files `launch/v1.8.5/`. Play shows version 30 (1.8.5).
4. Paste the release notes above. **Next**, fix any red warnings, then **Save** and **Send changes for review**.
5. Reviews usually take a few hours, sometimes up to 7 days.

Faster alternative, if the `PLAY_SERVICE_ACCOUNT_JSON` secret is set (check the
launch-readiness run): ask the agent to run **play-upload** with track `alpha`,
status `draft`, then do step 4 above in Play Console. Setup of that secret:
`docs/PLAY_STORE_LAUNCH.md` section 10.

## Step 2. Closed test rules (personal account)

Production needs **at least 12 testers opted in for 14 days in a row**.
1. In the closed track open **Testers**, create or pick an email list or Google Group, add 12 or more Gmail addresses (aim for 15 in case some drop out).
2. Copy the **opt-in link** and send it to each tester. Each tester must open it on a phone signed in with that Gmail, tap **Become a tester**, then install FieldOS from Play.
3. Testers should stay opted in for 14 days; opening the app once or twice is enough. Payment bypass code for testers: the reviewer/tester code in the project notes.
4. If the 14-day count was already running on an earlier build, it keeps counting; the new build just replaces the release.

## Step 3. Apply for production (after day 14)

1. **Dashboard** > **Apply for production** (shown once the 12 testers and 14 days are met). Answer the short questionnaire about the test (testers' feedback, what you changed).
2. Check the other Dashboard tasks are ticked: App content (privacy policy URL, data safety form, content rating, ads declaration, target audience), store listing, and the Play App Signing setup. Data safety answers: `docs/PLAY_STORE_LAUNCH.md` section 5.
3. Google reviews the application; expect up to 7 days.

## Step 4. Promote to production

1. **Test and release** > **Production** > **Create new release**. Use **Add from library** and pick the same 1.8.5 (30) bundle.
2. Paste the release notes, **Next**, then **Save** and **Send changes for review**.
3. Choose **Managed publishing off** so it goes live as soon as it is approved, then start with a staged rollout of 20 percent and raise it after a day with no crash reports.

## Owner items that still affect customers

- Email sign-up confirmation: production still auto-confirms emails until custom SMTP is set (issue #147; PR #302 added a one-step workflow). Do this before real customers join with email.
- Obfuscated build: the first install of this build needs one smoke test on a real phone (sign in, add an expense, check-in, DPR PDF).
- Other open owner steps: RevenueCat iOS key, Supabase organisation owner (#239), CERT-In contact email.
