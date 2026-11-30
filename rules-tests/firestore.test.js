import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  addDoc,
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

import { outsider, seed, startEnvironment, student, unverifiedStudent } from './helpers.js';

// alice and bob are verified students; their connection id is "alice_bob".
let env;
let alice; // Firestore as alice
let bob;

before(async () => {
  env = await startEnvironment();
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  alice = student(env, 'alice').firestore();
  bob = student(env, 'bob').firestore();
});

describe('users (profiles)', () => {
  const profile = () => ({
    fullName: 'Alice A.',
    sex: 'Female',
    program: 'Computer Science',
    year: 1,
    bio: 'Quiet and tidy.',
    updatedAt: serverTimestamp(),
  });

  test('a verified student can read any profile', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'users/bob'), { fullName: 'Bob' })]);
    await assertSucceeds(getDoc(doc(alice, 'users/bob')));
  });

  test('unverified and non-university accounts cannot read profiles', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'users/bob'), { fullName: 'Bob' })]);
    await assertFails(getDoc(doc(unverifiedStudent(env, 'carol').firestore(), 'users/bob')));
    await assertFails(getDoc(doc(outsider(env, 'dave').firestore(), 'users/bob')));
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'users/bob')));
  });

  test('the owner can write a valid profile', async () => {
    await assertSucceeds(setDoc(doc(alice, 'users/alice'), profile()));
  });

  test("nobody can write someone else's profile", async () => {
    await assertFails(setDoc(doc(bob, 'users/alice'), profile()));
  });

  test('sex must be Female or Male', async () => {
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), sex: 'Other' }));
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), gender: 'female' }));
  });

  test('unknown fields and the private student ID are rejected', async () => {
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), score: 100 }));
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), studentId: '36688' }));
  });

  test('the bio is limited to 300 characters', async () => {
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), bio: 'x'.repeat(301) }));
  });

  test('updatedAt must be the server time', async () => {
    await assertFails(setDoc(doc(alice, 'users/alice'), { ...profile(), updatedAt: new Date(0) }));
  });

  test('the owner can delete their profile, others cannot', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'users/alice'), { fullName: 'Alice' })]);
    await assertFails(deleteDoc(doc(bob, 'users/alice')));
    await assertSucceeds(deleteDoc(doc(alice, 'users/alice')));
  });
});

describe('private (student ID and contacts)', () => {
  const details = () => ({ studentId: '36688', phone: '+90 500 000 00 00', updatedAt: serverTimestamp() });

  test('the owner can write and read their details', async () => {
    await assertSucceeds(setDoc(doc(alice, 'private/alice'), details()));
    await assertSucceeds(getDoc(doc(alice, 'private/alice')));
  });

  test('another student cannot read them', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'private/alice'), { studentId: '36688' })]);
    await assertFails(getDoc(doc(bob, 'private/alice')));
  });

  test('the confirmed roommate can read them', async () => {
    await seed(env, [
      (db) => setDoc(doc(db, 'private/alice'), { studentId: '36688' }),
      (db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'confirmed' }),
    ]);
    await assertSucceeds(getDoc(doc(bob, 'private/alice')));
  });

  test('an accepted (not yet confirmed) match cannot read them', async () => {
    await seed(env, [
      (db) => setDoc(doc(db, 'private/alice'), { studentId: '36688' }),
      (db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'accepted' }),
    ]);
    await assertFails(getDoc(doc(bob, 'private/alice')));
  });

  test('blocks and push tokens are not allowed in private', async () => {
    await assertFails(setDoc(doc(alice, 'private/alice'), { ...details(), blocked: ['bob'] }));
  });
});

describe('questionnaire', () => {
  test('verified students can read questions but nobody can write them', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'questions/sleep_1'), { text: 'When?' })]);
    await assertSucceeds(getDoc(doc(alice, 'questions/sleep_1')));
    await assertFails(setDoc(doc(alice, 'questions/sleep_1'), { text: 'Changed' }));
  });

  test('the owner can save answers', async () => {
    await assertSucceeds(
      setDoc(doc(alice, 'answers/alice'), {
        answers: { sleep_1: 2 },
        dealbreakers: ['smoking'],
        isDraft: true,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('answers are private to their owner', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'answers/alice'), { answers: {}, isDraft: false })]);
    await assertFails(getDoc(doc(bob, 'answers/alice')));
  });

  test('answers reject unknown fields', async () => {
    await assertFails(
      setDoc(doc(alice, 'answers/alice'), {
        answers: {},
        isDraft: false,
        score: 100,
        updatedAt: serverTimestamp(),
      }),
    );
  });

});

describe('traits', () => {
  const profile = (sex) => ({
    sex,
    traits: { sleep: { self: 2, tolerance: null } },
    flags: [],
    dealbreakers: [],
    summary: { name: 'Alice', photoUrl: null, program: 'Economics', year: 1 },
  });

  beforeEach(async () => {
    await seed(env, [
      (db) => setDoc(doc(db, 'traits/bob'), profile('female')),
      (db) => setDoc(doc(db, 'traits/dave'), profile('male')),
    ]);
  });

  test('a student writes their own match profile', async () => {
    await assertSucceeds(
      setDoc(doc(alice, 'traits/alice'), { ...profile('female'), updatedAt: serverTimestamp() }),
    );
    await assertSucceeds(getDoc(doc(alice, 'traits/alice')));
  });

  test("nobody writes someone else's match profile or bad values", async () => {
    await assertFails(
      setDoc(doc(alice, 'traits/bob'), { ...profile('female'), updatedAt: serverTimestamp() }),
    );
    await assertFails(
      setDoc(doc(alice, 'traits/alice'), { ...profile('other'), updatedAt: serverTimestamp() }),
    );
    await assertFails(
      setDoc(doc(alice, 'traits/alice'), {
        ...profile('female'),
        answers: {},
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('students read same-sex profiles only', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'traits/alice'), profile('female'))]);

    await assertSucceeds(getDoc(doc(alice, 'traits/bob')));
    await assertFails(getDoc(doc(alice, 'traits/dave')));
    await assertSucceeds(
      getDocs(query(collection(alice, 'traits'), where('sex', '==', 'female'))),
    );
    await assertFails(getDocs(query(collection(alice, 'traits'), where('sex', '==', 'male'))));
    await assertFails(getDocs(collection(alice, 'traits')));
  });

  test('a student without a match profile reads nobody else', async () => {
    await assertFails(getDoc(doc(alice, 'traits/bob')));
  });
});

describe('recommendations', () => {
  const candidate = 'recommendations/alice/candidates/bob';

  beforeEach(async () => {
    await seed(env, [(db) => setDoc(doc(db, candidate), { score: 90, dismissed: false })]);
  });

  test('the owner can read and dismiss a candidate', async () => {
    await assertSucceeds(getDoc(doc(alice, candidate)));
    await assertSucceeds(updateDoc(doc(alice, candidate), { dismissed: true }));
  });

  test('the owner can hide a student that has no candidate document yet', async () => {
    await assertSucceeds(
      setDoc(doc(alice, 'recommendations/alice/candidates/carol'), { dismissed: true }),
    );
  });

  test('the owner cannot change the score or create scored candidates', async () => {
    await assertFails(updateDoc(doc(alice, candidate), { score: 100 }));
    await assertFails(setDoc(doc(alice, 'recommendations/alice/candidates/carol'), { score: 99 }));
    await assertFails(setDoc(doc(bob, 'recommendations/alice/candidates/carol'), { dismissed: true }));
  });

  test("others cannot read someone's candidates", async () => {
    await assertFails(getDoc(doc(bob, candidate)));
  });
});

describe('connections', () => {
  test('the two students can read their connection, others cannot', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'pending' })]);
    await assertSucceeds(getDoc(doc(alice, 'connections/alice_bob')));
    await assertFails(getDoc(doc(student(env, 'carol').firestore(), 'connections/alice_bob')));
  });

  test('either student can end an open connection', async () => {
    for (const status of ['pending', 'accepted', 'confirmed']) {
      await seed(env, [(db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status })]);
      await assertSucceeds(updateDoc(doc(bob, 'connections/alice_bob'), { status: 'ended' }));
    }
  });

  test('an ended or declined connection is read-only', async () => {
    for (const status of ['ended', 'declined']) {
      await seed(env, [(db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status })]);
      await assertFails(updateDoc(doc(alice, 'connections/alice_bob'), { status: 'ended' }));
    }
  });

  test('a student cannot jump to confirmed or edit other fields', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'accepted' })]);
    await assertFails(updateDoc(doc(alice, 'connections/alice_bob'), { status: 'confirmed' }));
    await assertFails(updateDoc(doc(alice, 'connections/alice_bob'), { status: 'ended', score: 100 }));
  });

  test('creating connections waits for Package D rules', async () => {
    await assertFails(setDoc(doc(alice, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'pending' }));
  });

  test('messages: participants can read, writing waits for Package D rules', async () => {
    await seed(env, [
      (db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'accepted' }),
      (db) => setDoc(doc(db, 'connections/alice_bob/messages/m1'), { senderId: 'bob', text: 'Hi' }),
    ]);
    await assertSucceeds(getDoc(doc(alice, 'connections/alice_bob/messages/m1')));
    await assertFails(getDoc(doc(student(env, 'carol').firestore(), 'connections/alice_bob/messages/m1')));
    await assertFails(addDoc(collection(alice, 'connections/alice_bob/messages'), { senderId: 'alice', text: 'Hey' }));
  });
});

describe('pushTokens', () => {
  test('the owner can save tokens but nobody can read them', async () => {
    await assertSucceeds(setDoc(doc(alice, 'pushTokens/alice'), { tokens: ['t1'], updatedAt: serverTimestamp() }));
    await assertFails(getDoc(doc(alice, 'pushTokens/alice')));
    await assertFails(setDoc(doc(bob, 'pushTokens/alice'), { tokens: ['t2'], updatedAt: serverTimestamp() }));
  });
});

describe('reports (Package B)', () => {
  const report = (overrides = {}) => ({
    reporterId: 'alice',
    reportedId: 'bob',
    reason: 'harassment',
    details: 'Rude messages',
    blocked: false,
    status: 'open',
    createdAt: serverTimestamp(),
    ...overrides,
  });

  test('a verified student can file a report', async () => {
    await assertSucceeds(addDoc(collection(alice, 'reports'), report()));
  });

  test('a report cannot be filed in someone else’s name or about yourself', async () => {
    await assertFails(addDoc(collection(alice, 'reports'), report({ reporterId: 'bob', reportedId: 'carol' })));
    await assertFails(addDoc(collection(alice, 'reports'), report({ reportedId: 'alice' })));
  });

  test('status must start as open and the reason must be known', async () => {
    await assertFails(addDoc(collection(alice, 'reports'), report({ status: 'closed' })));
    await assertFails(addDoc(collection(alice, 'reports'), report({ reason: 'boring' })));
  });

  test('details are limited to 500 characters', async () => {
    await assertFails(addDoc(collection(alice, 'reports'), report({ details: 'x'.repeat(501) })));
  });

  test('unverified accounts cannot report', async () => {
    await assertFails(addDoc(collection(unverifiedStudent(env, 'alice').firestore(), 'reports'), report()));
  });

  test('reports cannot be read, changed or deleted from the app', async () => {
    await seed(env, [(db) => setDoc(doc(db, 'reports/r1'), report({ createdAt: new Date() }))]);
    await assertFails(getDoc(doc(alice, 'reports/r1')));
    await assertFails(updateDoc(doc(alice, 'reports/r1'), { status: 'closed' }));
    await assertFails(deleteDoc(doc(alice, 'reports/r1')));
  });
});

describe('blocks (Package B)', () => {
  test('the owner can block and read their list', async () => {
    await assertSucceeds(
      setDoc(doc(alice, 'blocks/alice'), { uids: arrayUnion('bob'), updatedAt: serverTimestamp() }, { merge: true }),
    );
    await assertSucceeds(getDoc(doc(alice, 'blocks/alice')));
  });

  test("the block list is private and can't be edited by others", async () => {
    await seed(env, [(db) => setDoc(doc(db, 'blocks/alice'), { uids: ['bob'] })]);
    await assertFails(getDoc(doc(bob, 'blocks/alice')));
    await assertFails(setDoc(doc(bob, 'blocks/alice'), { uids: [], updatedAt: serverTimestamp() }));
  });

  test('a student cannot block themselves', async () => {
    await assertFails(setDoc(doc(alice, 'blocks/alice'), { uids: ['alice'], updatedAt: serverTimestamp() }));
  });
});

describe('default deny', () => {
  test('an unknown collection is closed', async () => {
    await assertFails(setDoc(doc(alice, 'secrets/x'), { a: 1 }));
    await assertFails(getDoc(doc(alice, 'secrets/x')));
  });
});
