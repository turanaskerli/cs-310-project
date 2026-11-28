# Security rules tests

Tests for `firestore.rules` and `storage.rules`, run on the Firebase Local
Emulator Suite with `@firebase/rules-unit-testing`. Every collection has at
least one allowed and one denied case. They never touch the live project
(the project id is `demo-roommate-finder`).

## Requirements

- Node.js 20 or newer
- Java 21 or newer for the emulators. Android Studio ships one: point
  `JAVA_HOME` at its `jbr` folder, e.g.
  `C:\Program Files\Android\Android Studio\jbr`.

## Run

```bash
cd rules-tests
npm install
npm run test:emulator
```

`test:emulator` starts the Firestore and Storage emulators, runs every
`*.test.js` file, and stops the emulators again.

## Adding rules for your collection

When you send a rules draft for your collection, add a `describe` block to
`firestore.test.js` with at least one allowed and one denied case, so the
merged file stays covered.
