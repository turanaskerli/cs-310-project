import { readFileSync } from 'node:fs';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';

// A "demo-" project id never touches the live Firebase project.
export const PROJECT_ID = 'demo-roommate-finder';

/** Starts a test environment that loads the repo's real rules files. */
export function startEnvironment() {
  return initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: readFileSync('../firestore.rules', 'utf8') },
    storage: { rules: readFileSync('../storage.rules', 'utf8') },
  });
}

/** A verified student on the university domain. */
export function student(env, uid) {
  return env.authenticatedContext(uid, {
    email: `${uid}@sabanciuniv.edu`,
    email_verified: true,
  });
}

/** Signed in, but has not opened the verification email yet. */
export function unverifiedStudent(env, uid) {
  return env.authenticatedContext(uid, {
    email: `${uid}@sabanciuniv.edu`,
    email_verified: false,
  });
}

/** Verified, but not a university address. */
export function outsider(env, uid) {
  return env.authenticatedContext(uid, {
    email: `${uid}@gmail.com`,
    email_verified: true,
  });
}

/** Writes test data with the rules switched off. */
export async function seed(env, writes) {
  await env.withSecurityRulesDisabled(async (context) => {
    for (const write of writes) await write(context.firestore());
  });
}
