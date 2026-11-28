import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { getBytes, ref, uploadBytes } from 'firebase/storage';

import { startEnvironment, student, unverifiedStudent } from './helpers.js';

let env;

before(async () => {
  env = await startEnvironment();
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearStorage();
});

const image = { contentType: 'image/jpeg' };
const smallPhoto = new Uint8Array(1024);

describe('profile photos (storage.rules)', () => {
  test('the owner can upload an image', async () => {
    const storage = student(env, 'alice').storage();
    await assertSucceeds(uploadBytes(ref(storage, 'photos/alice/avatar.jpg'), smallPhoto, image));
  });

  test("nobody can upload into someone else's folder", async () => {
    const storage = student(env, 'bob').storage();
    await assertFails(uploadBytes(ref(storage, 'photos/alice/avatar.jpg'), smallPhoto, image));
  });

  test('only images are accepted', async () => {
    const storage = student(env, 'alice').storage();
    await assertFails(
      uploadBytes(ref(storage, 'photos/alice/avatar.jpg'), smallPhoto, { contentType: 'application/pdf' }),
    );
  });

  test('photos must be under 5 MB', async () => {
    const storage = student(env, 'alice').storage();
    const tooBig = new Uint8Array(5 * 1024 * 1024 + 1);
    await assertFails(uploadBytes(ref(storage, 'photos/alice/avatar.jpg'), tooBig, image));
  });

  test('verified students can see photos, unverified ones cannot', async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      await uploadBytes(ref(context.storage(), 'photos/alice/avatar.jpg'), smallPhoto, image);
    });
    await assertSucceeds(getBytes(ref(student(env, 'bob').storage(), 'photos/alice/avatar.jpg')));
    await assertFails(getBytes(ref(unverifiedStudent(env, 'carol').storage(), 'photos/alice/avatar.jpg')));
  });

  test('any other path is closed', async () => {
    const storage = student(env, 'alice').storage();
    await assertFails(uploadBytes(ref(storage, 'uploads/alice/file.jpg'), smallPhoto, image));
  });
});
