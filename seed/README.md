# Demo students for the matching

`seed-demo-students.js` writes 50 demo students (25 female, 25 male) to
`users/{uid}` and `traits/{uid}`, so the Matches tab has Firestore data to
score before every classmate has signed up. Their uids start with `demo_`.

The app does all the scoring (`lib/services/matching/matching_engine.dart`);
this script only writes match profiles in the format the app reads
(`lib/models/match_profile.dart`).

```bash
cd seed
npm install

# Emulator
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node seed-demo-students.js --project demo-roommate-finder

# Live project (service account key from Project settings > Service accounts;
# never commit it)
GOOGLE_APPLICATION_CREDENTIALS=path/to/key.json node seed-demo-students.js --project <project-id>

# Remove the demo students again
node seed-demo-students.js --project <project-id> --clear
```

A seeded female student sees 12 to 17 female matches between 75% and 94%,
and never a male student.
