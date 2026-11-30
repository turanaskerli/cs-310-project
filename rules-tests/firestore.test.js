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
  increment,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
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

  test('messages: participants can read, others cannot', async () => {
    await seed(env, [
      (db) => setDoc(doc(db, 'connections/alice_bob'), { users: ['alice', 'bob'], status: 'accepted' }),
      (db) => setDoc(doc(db, 'connections/alice_bob/messages/m1'), { senderUid: 'bob', text: 'Hi' }),
    ]);
    await assertSucceeds(getDoc(doc(alice, 'connections/alice_bob/messages/m1')));
    await assertFails(getDoc(doc(student(env, 'carol').firestore(), 'connections/alice_bob/messages/m1')));
  });
});

describe('connections: requests and chat (Package D)', () => {
  const ref = (db) => doc(db, 'connections/alice_bob');

  // A request from alice to bob, as FirebaseConnectionService writes it.
  const request = (overrides = {}) => ({
    users: ['alice', 'bob'],
    fromUid: 'alice',
    toUid: 'bob',
    fromSummary: { name: 'Alice', photoUrl: null, program: 'Computer Science', year: 1 },
    toSummary: { name: 'Bob', photoUrl: null, program: 'Economics', year: 1 },
    status: 'pending',
    score: 88,
    confirmedBy: [],
    unreadCount: { alice: 0, bob: 0 },
    createdAt: serverTimestamp(),
    ...overrides,
  });

  // The same request from bob to alice.
  const requestFromBob = () =>
    request({ users: ['bob', 'alice'], fromUid: 'bob', toUid: 'alice', unreadCount: { bob: 0, alice: 0 } });

  // A stored connection (written with the rules off).
  const stored = (overrides = {}) => ({ ...request(), createdAt: new Date(0), ...overrides });
  const seedConnection = (overrides = {}) => seed(env, [(db) => setDoc(ref(db), stored(overrides))]);

  describe('sending', () => {
    test('a student can send a complete request to the pair document', async () => {
      await assertSucceeds(setDoc(ref(alice), request()));
    });

    test('before it exists, only the two students can look the pair up', async () => {
      await assertSucceeds(getDoc(ref(alice)));
      await assertSucceeds(getDoc(ref(bob)));
      await assertFails(getDoc(ref(student(env, 'carol').firestore())));
    });

    test('lists must ask for my own connections', async () => {
      await seedConnection();
      await assertSucceeds(getDocs(query(collection(alice, 'connections'), where('users', 'array-contains', 'alice'))));
      await assertSucceeds(
        getDocs(
          query(
            collection(bob, 'connections'),
            where('users', 'array-contains', 'bob'),
            where('toUid', '==', 'bob'),
            where('status', '==', 'pending'),
          ),
        ),
      );
      await assertSucceeds(
        getDocs(
          query(
            collection(alice, 'connections'),
            where('users', 'array-contains', 'alice'),
            where('status', 'in', ['accepted', 'confirmed']),
          ),
        ),
      );
      await assertFails(getDocs(collection(alice, 'connections')));
      await assertFails(getDocs(query(collection(alice, 'connections'), where('toUid', '==', 'bob'))));
    });

    test('a request must come from me, to the right document, and be complete', async () => {
      // Pretending to be alice.
      await assertFails(setDoc(ref(bob), request()));
      // Wrong document id for the pair.
      await assertFails(setDoc(doc(alice, 'connections/bob_alice'), request()));
      await assertFails(setDoc(doc(alice, 'connections/alice_carol'), request()));
      // Already accepted, already confirmed, or with unread messages.
      await assertFails(setDoc(ref(alice), request({ status: 'accepted' })));
      await assertFails(setDoc(ref(alice), request({ confirmedBy: ['alice'] })));
      await assertFails(setDoc(ref(alice), request({ unreadCount: { alice: 0, bob: 5 } })));
      // Unknown fields, a made-up score, a phone time, or a wrong users list.
      await assertFails(setDoc(ref(alice), request({ lastMessage: 'Hi' })));
      await assertFails(setDoc(ref(alice), request({ score: 150 })));
      await assertFails(setDoc(ref(alice), request({ createdAt: new Date() })));
      await assertFails(setDoc(ref(alice), request({ users: ['alice', 'bob', 'carol'] })));
      await assertFails(setDoc(ref(alice), request({ fromSummary: { name: 'x'.repeat(81) } })));
      await assertFails(setDoc(ref(alice), request({ toSummary: { name: 'Bob', year: 'first' } })));
      await assertFails(setDoc(ref(alice), request({ toSummary: { name: 'Bob', photoUrl: 42 } })));
    });

    test('a request to myself is rejected', async () => {
      await assertFails(
        setDoc(
          doc(alice, 'connections/alice_alice'),
          request({ users: ['alice', 'alice'], toUid: 'alice', unreadCount: { alice: 0 } }),
        ),
      );
    });

    test('nobody can send a request across a block, in either direction', async () => {
      await seed(env, [(db) => setDoc(doc(db, 'blocks/bob'), { uids: ['alice'] })]);
      await assertFails(setDoc(ref(alice), request()));
      await env.clearFirestore();
      await seed(env, [(db) => setDoc(doc(db, 'blocks/alice'), { uids: ['bob'] })]);
      await assertFails(setDoc(ref(alice), request()));
    });

    test('a declined, cancelled or ended pair can start again; an open one cannot', async () => {
      for (const status of ['declined', 'cancelled', 'ended']) {
        await seedConnection({ status, lastMessage: 'Old chat' });
        await assertSucceeds(setDoc(ref(bob), requestFromBob()));
      }
      for (const status of ['pending', 'accepted', 'confirmed']) {
        await seedConnection({ status });
        await assertFails(setDoc(ref(bob), requestFromBob()));
      }
    });

    test('connections are never deleted', async () => {
      await seedConnection();
      await assertFails(deleteDoc(ref(alice)));
    });
  });

  describe('answering', () => {
    const answer = (status) => ({ status, respondedAt: serverTimestamp() });

    test('only the receiver accepts or declines', async () => {
      await seedConnection();
      await assertFails(updateDoc(ref(alice), answer('accepted')));
      await assertSucceeds(updateDoc(ref(bob), answer('accepted')));

      await seedConnection();
      await assertFails(updateDoc(ref(alice), answer('declined')));
      await assertSucceeds(updateDoc(ref(bob), answer('declined')));
    });

    test('only the sender cancels', async () => {
      await seedConnection();
      await assertFails(updateDoc(ref(bob), answer('cancelled')));
      await assertSucceeds(updateDoc(ref(alice), answer('cancelled')));
    });

    test('an answer needs the server time and changes nothing else', async () => {
      await seedConnection();
      await assertFails(updateDoc(ref(bob), { status: 'accepted', respondedAt: new Date() }));
      await assertFails(updateDoc(ref(bob), { ...answer('accepted'), score: 100 }));
      await assertFails(updateDoc(ref(bob), { status: 'accepted' }));
    });

    test('an answered request cannot be answered again', async () => {
      await seedConnection({ status: 'declined' });
      await assertFails(updateDoc(ref(bob), answer('accepted')));
      await seedConnection({ status: 'cancelled' });
      await assertFails(updateDoc(ref(bob), answer('accepted')));
    });
  });

  describe("we're roommates", () => {
    test('each student confirms only themselves; the second one sets confirmed', async () => {
      await seedConnection({ status: 'accepted' });
      // Confirming for the other student, or finishing alone.
      await assertFails(updateDoc(ref(alice), { confirmedBy: ['bob'] }));
      await assertFails(
        updateDoc(ref(alice), { confirmedBy: ['alice'], status: 'confirmed', confirmedAt: serverTimestamp() }),
      );
      await assertSucceeds(updateDoc(ref(alice), { confirmedBy: ['alice'] }));
      // Twice is not allowed.
      await assertFails(updateDoc(ref(alice), { confirmedBy: ['alice', 'alice'] }));
      // Bob completes it, which must set the status.
      await assertFails(updateDoc(ref(bob), { confirmedBy: ['alice', 'bob'] }));
      await assertSucceeds(
        updateDoc(ref(bob), { confirmedBy: ['alice', 'bob'], status: 'confirmed', confirmedAt: serverTimestamp() }),
      );
    });

    test('then each can read the other student ID', async () => {
      await seed(env, [
        (db) => setDoc(doc(db, 'private/alice'), { studentId: '36688' }),
        (db) => setDoc(ref(db), stored({ status: 'accepted', confirmedBy: ['alice'] })),
      ]);
      await assertFails(getDoc(doc(bob, 'private/alice')));
      await assertSucceeds(
        updateDoc(ref(bob), { confirmedBy: ['alice', 'bob'], status: 'confirmed', confirmedAt: serverTimestamp() }),
      );
      await assertSucceeds(getDoc(doc(bob, 'private/alice')));
    });

    test('a pending request cannot be confirmed', async () => {
      await seedConnection();
      await assertFails(updateDoc(ref(bob), { confirmedBy: ['bob'] }));
    });
  });

  describe('chat', () => {
    const message = (db, overrides = {}) => ({ senderUid: 'alice', text: 'Hi Bob!', sentAt: serverTimestamp(), ...overrides });
    const summary = (overrides = {}) => ({
      lastMessage: 'Hi Bob!',
      lastMessageSenderUid: 'alice',
      lastMessageAt: serverTimestamp(),
      'unreadCount.bob': increment(1),
      ...overrides,
    });

    // The message and the chat summary in one batch, as FirebaseChatService sends them.
    const send = (db, { messageFields = {}, summaryFields = {} } = {}) => {
      const batch = writeBatch(db);
      batch.set(doc(db, 'connections/alice_bob/messages/m1'), message(db, messageFields));
      batch.update(ref(db), summary(summaryFields));
      return batch.commit();
    };

    test('a student can send a message with the chat summary', async () => {
      await seedConnection({ status: 'accepted' });
      await assertSucceeds(send(alice));
    });

    test('also once confirmed as roommates', async () => {
      await seedConnection({ status: 'confirmed', confirmedBy: ['alice', 'bob'] });
      await assertSucceeds(send(alice));
    });

    test('a message without the chat summary is rejected', async () => {
      await seedConnection({ status: 'accepted' });
      await assertFails(setDoc(doc(alice, 'connections/alice_bob/messages/m1'), message(alice)));
    });

    test('1000 Turkish letters fit', async () => {
      await seedConnection({ status: 'accepted' });
      const turkish = 'ş'.repeat(1000);
      await assertSucceeds(send(alice, { messageFields: { text: turkish }, summaryFields: { lastMessage: turkish } }));
    });

    test('1000 emoji fit', async () => {
      await seedConnection({ status: 'accepted' });
      const emoji = '😀'.repeat(1000);
      await assertSucceeds(send(alice, { messageFields: { text: emoji }, summaryFields: { lastMessage: emoji } }));
    });

    test('a message must be my own, non-empty and not too long', async () => {
      await seedConnection({ status: 'accepted' });
      await assertFails(send(alice, { messageFields: { senderUid: 'bob' } }));
      await assertFails(send(alice, { messageFields: { text: '' } }));
      await assertFails(send(alice, { messageFields: { text: 'x'.repeat(4001) } }));
      await assertFails(send(alice, { messageFields: { sentAt: new Date() } }));
      await assertFails(send(alice, { messageFields: { edited: true } }));
    });

    test('the summary must name me and count one unread for my partner', async () => {
      await seedConnection({ status: 'accepted' });
      await assertFails(send(alice, { summaryFields: { lastMessageSenderUid: 'bob' } }));
      await assertFails(send(alice, { summaryFields: { 'unreadCount.bob': increment(5) } }));
      await assertFails(send(alice, { summaryFields: { 'unreadCount.bob': 0, 'unreadCount.alice': increment(1) } }));
      await assertFails(send(alice, { summaryFields: { status: 'confirmed' } }));
    });

    test('no messages before accepting, after ending, or from outside', async () => {
      for (const status of ['pending', 'declined', 'ended']) {
        await seedConnection({ status });
        await assertFails(send(alice));
      }
      await seedConnection({ status: 'accepted' });
      await assertFails(send(student(env, 'carol').firestore()));
    });

    test('messages cannot be edited or deleted', async () => {
      await seed(env, [
        (db) => setDoc(ref(db), stored({ status: 'accepted' })),
        (db) => setDoc(doc(db, 'connections/alice_bob/messages/m1'), { senderUid: 'alice', text: 'Hi', sentAt: new Date(0) }),
      ]);
      await assertFails(updateDoc(doc(alice, 'connections/alice_bob/messages/m1'), { text: 'Bye' }));
      await assertFails(deleteDoc(doc(alice, 'connections/alice_bob/messages/m1')));
    });

    test('opening the chat clears only my own unread count', async () => {
      await seedConnection({ status: 'accepted', unreadCount: { alice: 2, bob: 1 } });
      await assertFails(updateDoc(ref(alice), { 'unreadCount.bob': 0 }));
      await assertFails(updateDoc(ref(alice), { 'unreadCount.alice': 1 }));
      await assertSucceeds(updateDoc(ref(alice), { 'unreadCount.alice': 0 }));
    });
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
