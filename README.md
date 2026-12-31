<div align="center">

# 🏠 SuMate

**Find a roommate you'll actually get along with, before dorm applications open.**

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-FFCA28?style=for-the-badge&logo=firebase&logoColor=black)
![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)

CS 310 Mobile Application Development · Sabancı University · **Group 42**

</div>

---

## 📖 About the project

At Sabancı University, as at many universities in Turkey and Europe, students who apply for the dorms without a roommate are paired **at random**. New students usually don't know anyone on campus yet, so they end up living with a stranger. Differences in sleep schedule, cleanliness, noise, guests and personal boundaries are one of the most common sources of stress in the first year.

The dorm application already lets two students request each other as roommates using their **student IDs**. **SuMate** (first proposed as Roommate Finder) helps students make good use of that option: it matches them by compatibility, gives them time to get to know each other, and lets them apply for the dorm together.

**Intended users:** Sabancı students planning to live in the dorms, especially first-year and exchange students who don't yet know anyone on campus.

## ⚙️ How it works

```mermaid
flowchart LR
    A[Sign up with<br/>@sabanciuniv.edu] --> B[Create<br/>profile]
    B --> C[Answer the<br/>questionnaire]
    C --> D[Get ranked<br/>matches]
    D --> E[Send request<br/>& chat]
    E --> F[Both confirm<br/>roommate]
    F --> G[Student IDs shared,<br/>apply together]
```

1. **Sign up** with a verified university email.
2. **Answer a questionnaire** about sleep, cleanliness, noise, guests, studying and lifestyle, plus dealbreakers like smoking.
3. **Get matches**, each with a compatibility score and the reasons behind it, e.g. *"You both sleep before midnight and prefer a quiet room."*
4. **Send a request.** If the other student accepts, a chat opens so you can get to know each other.
5. **Confirm.** When both students confirm, each sees the other's student ID for the dorm application.

> 💡 **Honest answers by design.** The questionnaire asks about concrete behavior (*"How long do dishes usually sit before you wash them?"*) instead of self-ratings. The app matches similar people rather than judging them, so an untrue answer only leads to a worse match for the user.

## ✨ Features

### Core features

- [x] 🔐 **Verified sign-up:** only `@sabanciuniv.edu` emails, with email verification
- [x] 👤 **Student profile:** name, photo, program, year, sex and a short bio
- [x] 📝 **Compatibility questionnaire:** grouped sections plus dealbreakers
- [x] 🎯 **Matching:** ranked list with a % score and the main reasons for each match
- [x] 🤝 **Roommate requests:** send, accept or decline; contact details stay hidden until both accept
- [x] 💬 **In-app chat:** real-time messaging between matched students
- [x] ✅ **Roommate confirmation:** student IDs revealed only after both confirm

### Optional features (if time allows)

- [ ] 🔔 Push notifications for new requests and messages
- [x] 🚫 Block and report users
- [x] ✏️ Edit questionnaire answers later
- [ ] 🧩 Detect contradictory answers
- [ ] 🔍 Filters on the match list
- [ ] ⏰ Reminder before the dorm application deadline
- [ ] 🌙 Dark mode

We dropped **Hide profile once a roommate is found** so that every profile stays visible and matching always has students to score.

## 🛠️ Tech stack

| Layer | Technology |
|---|---|
| Mobile app | Flutter (Dart), Android |
| State management | Provider |
| Local settings | Shared Preferences (whether Welcome was already shown) |
| Authentication | Firebase Authentication |
| Database | Cloud Firestore, with its built-in cache on the phone for offline use |
| Profile photos | Saved in the Firestore profile as a small JPEG (480 px, at most 300 KB) |
| Server logic | Security rules on the free Spark plan; no Cloud Functions |

No external API is needed: the matching algorithm is our own code.

## 🏗️ Architecture

```mermaid
flowchart TB
    UI[Screens & Widgets] --> P[Providers<br/>state management]
    P --> S[Services]
    S --> ME[Matching engine<br/>our own Dart code]
    S --> AUTH[Firebase Auth]
    S --> DB[(Cloud Firestore)]
    S --> SP[Shared Preferences]
    R[Security rules] -. check every read and write .-> DB
```

Screens never talk to Firebase directly. They read state from **providers**, providers call **services**, and only services touch Firebase. The project stays on the free Spark plan, so there are no Cloud Functions: matching runs in the app, and the **security rules** are what protect the data, because every read and write is checked on the server.

### Project structure

```
lib/
├── models/      # AppUser, Question, AnswerSet, MatchProfile, Recommendation,
│                #   Connection, Message, Report, BlockedStudent
├── services/
│   ├── firebase/   # The Firebase services the app uses (auth, users, questionnaire,
│   │               #   matches, connections, chat, reports, network)
│   ├── matching/   # The matching engine: filters, scores and reasons
│   └── mock/       # Mock services for the widget tests
├── providers/   # App state: Auth, User, Questionnaire, Matches, Connections, Network
├── screens/     # auth, onboarding, questionnaire, matches, requests, chat, profile, settings
├── widgets/     # Reusable UI components
└── utils/       # Theme, routes, validators

test/            # Widget and unit tests
rules-tests/     # Security rules tests on the Local Emulator Suite
seed/            # Script that adds 50 demo students for the matching
firestore.rules  # Firestore security rules
storage.rules    # Storage rules, for if photos ever move to Cloud Storage
```

## 📴 Saved data and offline use

| What | Where it is kept |
|---|---|
| Profiles, answers, matches, requests, chats, reports and blocks | Cloud Firestore; what was already loaded is also in Firestore's cache on the phone |
| The signed-in session | Firebase Authentication, so the student stays signed in |
| Whether Welcome was already shown | Shared Preferences |

The app never saves passwords on the phone.

- **Offline banner:** when the app cannot reach Firestore, a bar above every signed-in screen says that saved data may be out of date. It disappears when the connection is back, and the lists refresh by themselves because they are live Firestore listeners.
- **Requests and roommate confirmation** need the server. Without a connection they tell the student to check it, after 10 seconds at most.
- **Chat messages** written offline are kept on the phone and sent when the connection is back.

To try it, sign in, open Requests and Chats, then turn on airplane mode.

## 🔒 Privacy

- Only verified university students can use the app.
- Student IDs and contact details are shown **only** after both students confirm each other.
- No questions about sensitive topics such as religion or health (in line with KVKK).
- Users can edit their profile and answers, remove their photo, block or report other students, end a chat, or delete their account at any time.

## 🚀 Getting started

### Requirements

| Tool | Version |
|---|---|
| Flutter | **3.47.x** stable (developed and tested with 3.47.7 and 3.47.9); check with `flutter --version` |
| Dart | 3.8 or newer (bundled with Flutter) |
| Android Studio | with the **Flutter** and **Dart** plugins, plus an Android emulator or an Android phone with USB debugging |
| Android NDK | **28.2.13676358** (Android Studio → Settings → Android SDK → SDK Tools → *Show Package Details*) |
| Node.js | 20 or newer, **only** for the security rules tests and the local emulators |
| Java | 21 or newer, **only** for the emulators; Android Studio ships one in its `jbr` folder |

Run `flutter doctor` to check your setup.

### Firebase

The app uses the team's Firebase project **`roommate-finder-group42-4ee95`** on the free **Spark** plan:

| Service | Used for |
|---|---|
| Firebase Authentication (email and password) | Sign up, email verification, log in, password reset, account deletion |
| Cloud Firestore | Profiles with their photos, questionnaire answers, recommendations, requests, chats, reports and blocks |

The project has no Cloud Storage bucket, so a profile photo is shrunk to 480 px and saved in the student's Firestore profile (`users/{uid}.photoUrl`, at most 300 KB; the rules check the same limit).

Nothing needs to be set up to run the app: the Firebase settings are already in `lib/firebase_options.dart` (they are not secret). The project files are in the repository too:

| File | What it is |
|---|---|
| `firebase.json`, `.firebaserc` | Project id and the Local Emulator Suite ports |
| `firestore.rules` | Security rules: verified `@sabanciuniv.edu` students only, owner-only writes, field whitelists, default deny |
| `storage.rules` | Rules for profile photos in Cloud Storage, kept for if the project ever gets a bucket; the app does not use Storage now |
| `firestore.indexes.json` | Composite indexes for the Matches, Requests and Chats queries |

Because the project stays on the Spark plan, there are no Cloud Functions: work that would run there (matching, ending connections, deleting an account) runs in the app, and the security rules decide what each student may read and write.

To change the live project's rules or indexes you need Editor access to the Firebase project:

```bash
npm install -g firebase-tools
firebase login
firebase deploy --only firestore:rules,firestore:indexes
```

### Run the app

```bash
# 1. Clone the repository
git clone https://github.com/turanaskerli/cs-310-project.git
cd cs-310-project

# 2. Install dependencies
flutter pub get

# 3. Start an emulator (or plug in a phone), then run
flutter devices
flutter run
```

In Android Studio: **File → Open** the `cs-310-project` folder (the one that contains `pubspec.yaml`), run **Pub get**, pick your emulator in the device list (not *Windows (desktop)*) and press ▶ on `lib/main.dart`.

When the app opens it checks who is signed in: a signed-in student goes straight to the main tabs (the session survives closing the app), a student who has not verified their email goes to Verify email, and a signed-out student sees Welcome the first time and Log in after that (remembered on the phone with Shared Preferences).

### Run the tests

```bash
flutter analyze
flutter test
```

`flutter test` runs the widget and unit tests without Firebase access: screens are tested on mock services, and the Firebase services on in-memory fakes (`fake_cloud_firestore`, `firebase_auth_mocks`).

The security rules have their own tests, which run on the Firebase Local Emulator Suite and never touch the live project:

```bash
cd rules-tests
npm install
npm run test:emulator
```

If the emulators cannot find Java, point `JAVA_HOME` at Android Studio's bundled Java first, for example `C:\Program Files\Android\Android Studio\jbr` on Windows. See `rules-tests/README.md` for details.

### Try the app

- **Sign up:** Welcome → Sign up with an `@sabanciuniv.edu` email, a password of 8+ characters and the terms ticked → open the link in the verification email → **I've verified** → Consent → Basic profile → Honesty intro → Questionnaire → Dealbreakers → Review and submit → main tabs.
- **Log in:** Welcome → Log in → main tabs (Matches, Requests, Chats, Profile). A wrong password shows "Wrong email or password."; **Forgot password?** sends a real reset email.
- **Stay signed in:** close the app and open it again; you land on the main tabs.
- **Matches:** the Matches tab ranks students of the same sex by compatibility, with a % score and the main reasons. Tap a card for Match detail, which compares your answers side by side.
- **Request and chat:** tap **Request** on a card or **Send request** on Match detail. The other student accepts or declines in their Requests tab (sign in with a second account to try both sides), and a chat opens in Chats for both.
- **Confirm a roommate:** in the chat, tap **We're roommates**. Once both students confirm, Roommate confirmed shows the other student's ID to copy for the dorm application. **End chat** is in the chat menu.
- **Report or block:** Match detail → **Report or block**. Settings → Blocked users lists blocked students and can unblock them.
- **Edit:** Profile → **Edit profile** (including **Remove photo**) or **Edit answers**.
- **Log out / delete account:** Profile → Settings. After logging out, Back cannot return to the signed-in screens.

Demo students added with `seed/` appear in Matches, but nobody signs in as them, so they never answer requests. The test account for graders is in the submission PDF, not in this repository.

### Troubleshooting

- **"Dart SDK is not configured" / "Dart support is not enabled":** set the Flutter SDK path in **Settings → Languages & Frameworks → Flutter**, and make sure you opened the folder that contains `pubspec.yaml`, not a parent folder.
- **"No Windows desktop project configured":** the device list is on *Windows (desktop)*. Choose your Android emulator instead.
- **Build fails with "NDK … not found":** install NDK **28.2.13676358** as described under Requirements, then press ▶ again.
- **"Email sign-in is not turned on for this app yet":** enable **Email/Password** in the Firebase console under Authentication → Sign-in method.
- **Android license errors:** run `flutter doctor --android-licenses` and accept them.

## 🐞 Known issues

- Matches stays on its loading view when the app is closed and reopened without a connection; Requests and Chats show their saved lists.
- Saving the questionnaire or the profile without a connection can keep loading, although Firestore sends the change later.

## 👥 Team

| Member | Student ID | Responsibility |
|---|---|---|
| **Turan Asgarli** | 36689 | Backend: questionnaire and matching algorithm |
| **Murad Mammadov** | 36688 | Frontend: screens, navigation and UI |
| **Bassam Khoja** | 36035 | Backend: sign-up, profiles and security |
| **Mustafa Arda Terzi** | 35266 | Backend: roommate requests, chat and notifications |

## 📌 Project status

🚧 **Step 5: Persistence, testing and final build** (due 4 January 2027). All seven core features run on Firebase: sign-up and email verification, profiles and photos, questionnaire answers, matches, requests, real-time chat and roommate confirmation, plus reports, blocks and account deletion. `lib/services/app_services.dart` switches every service to its Firebase version when the app starts; the mock services are only used by the tests.

---

<div align="center">
Made by Group 42 for CS 310 at Sabancı University
</div>
