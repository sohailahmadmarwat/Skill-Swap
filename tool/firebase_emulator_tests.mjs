import assert from 'node:assert/strict';

const projectId = 'demo-skillswap';
const firestoreBase =
  `http://127.0.0.1:8180/v1/projects/${projectId}/databases/(default)/documents`;
const authBase = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const storageBase = 'http://127.0.0.1:9199/v0';
const storageBucket = `${projectId}.appspot.com`;
let passed = 0;

async function responseJson(response) {
  const text = await response.text();
  return text ? JSON.parse(text) : null;
}

async function setEmailVerified(user, emailVerified) {
  const response = await fetch(`${authBase}/projects/${projectId}/accounts:update`, {
    method: 'POST',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      localId: user.uid,
      emailVerified,
    }),
  });
  const body = await responseJson(response);
  assert.equal(response.status, 200, JSON.stringify(body));

  // Sign in again so the test uses a newly issued token carrying the updated
  // email_verified claim, rather than relying on accounts:update token behavior.
  const signInResponse = await fetch(
    `${authBase}/accounts:signInWithPassword?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: user.email,
        password: user.password,
        returnSecureToken: true,
      }),
    },
  );
  const signInBody = await responseJson(signInResponse);
  assert.equal(signInResponse.status, 200, JSON.stringify(signInBody));
  const claims = JSON.parse(
    Buffer.from(signInBody.idToken.split('.')[1], 'base64url').toString('utf8'),
  );
  assert.equal(
    claims.email_verified,
    emailVerified,
    `Expected refreshed token email_verified=${emailVerified}, got ${claims.email_verified}.`,
  );
  user.token = signInBody.idToken;
  return user;
}

async function createUser({ emailVerified = true } = {}) {
  const response = await fetch(
    `${authBase}/accounts:signUp?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: `student-${crypto.randomUUID()}@example.test`,
        password: 'test-password-123',
        returnSecureToken: true,
      }),
    },
  );
  const body = await responseJson(response);
  assert.equal(response.status, 200, JSON.stringify(body));
  return setEmailVerified(
    {
      uid: body.localId,
      token: body.idToken,
      email: body.email,
      password: 'test-password-123',
    },
    emailVerified,
  );
}

function encodeValue(value) {
  if (value === null) return { nullValue: null };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (typeof value === 'string') return { stringValue: value };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'number') {
    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(encodeValue) } };
  }
  if (typeof value === 'object') {
    return { mapValue: { fields: encodeFields(value) } };
  }
  throw new TypeError(`Unsupported Firestore test value: ${value}`);
}

function encodeFields(fields) {
  return Object.fromEntries(
    Object.entries(fields).map(([key, value]) => [key, encodeValue(value)]),
  );
}

function updateWrite(collection, id, fields, options = {}) {
  const write = {
    update: {
      name: `projects/${projectId}/databases/(default)/documents/${collection}/${id}`,
      fields: encodeFields(fields),
    },
    updateMask: { fieldPaths: Object.keys(fields) },
  };
  if (options.transforms) write.updateTransforms = options.transforms;
  if (options.precondition) write.currentDocument = options.precondition;
  return write;
}

const pairIdOf = (first, second) => [first, second].sort().join('_');

function pairWrite(sender, receiver, requestId) {
  return updateWrite('requestPairs', pairIdOf(sender, receiver), { requestId }, {
    transforms: serverTimestampTransforms('updatedAt'),
  });
}

// New requests must claim their pair record. Most tests are about something
// else, so it is freed and claimed here for them.
async function commit(token, writes) {
  const claims = [];
  for (const { update, currentDocument } of writes) {
    const [collection, id] = update?.name.split('/documents/')[1].split('/') ?? [];
    if (collection !== 'swapRequests' || currentDocument?.exists !== false) continue;
    const { senderUid, receiverUid } = update.fields;
    if (token === 'owner' || !senderUid || !receiverUid) continue;
    const pair = [senderUid.stringValue, receiverUid.stringValue];
    await rawCommit('owner', [deleteWrite('requestPairs', pairIdOf(...pair))]);
    claims.push(pairWrite(...pair, id));
  }
  return rawCommit(token, [...writes, ...claims]);
}

async function rawCommit(token, writes) {
  return fetch(`${firestoreBase}:commit`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ writes }),
  });
}

async function getDocument(collection, id, token) {
  return fetch(`${firestoreBase}/${collection}/${id}`, {
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

async function queryDocuments(collection, field, value, token) {
  return fetch(`${firestoreBase}:runQuery`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: collection }],
        where: {
          fieldFilter: {
            field: { fieldPath: field },
            op: 'EQUAL',
            value: encodeValue(value),
          },
        },
      },
    }),
  });
}

async function queryArrayContainsDocuments(collection, field, value, token) {
  return fetch(`${firestoreBase}:runQuery`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: collection }],
        where: {
          fieldFilter: {
            field: { fieldPath: field },
            op: 'ARRAY_CONTAINS',
            value: encodeValue(value),
          },
        },
      },
    }),
  });
}

async function querySubcollection(parentPath, collection, token) {
  return fetch(`${firestoreBase}/${parentPath}:runQuery`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: collection }],
        orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'ASCENDING' }],
      },
    }),
  });
}

function deleteWrite(collection, id) {
  return {
    delete: `projects/${projectId}/databases/(default)/documents/${collection}/${id}`,
  };
}

function serverTimestampTransforms(...fieldPaths) {
  return fieldPaths.map((fieldPath) => ({
    fieldPath,
    setToServerValue: 'REQUEST_TIME',
  }));
}

function profileFields(overrides = {}) {
  return {
    displayName: 'Emulator Student',
    department: 'CS',
    bio: 'A test profile.',
    teachSkills: ['Dart'],
    learnSkills: ['Design'],
    teachSkillKeys: ['dart'],
    learnSkillKeys: ['design'],
    photoPath: null,
    ...overrides,
  };
}

async function createProfile(user, fields, id = user.uid) {
  return commit(user.token, [
    updateWrite('publicProfiles', id, fields, {
      transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
      precondition: { exists: false },
    }),
  ]);
}

async function check(name, callback) {
  await callback();
  passed++;
  console.log(`PASS ${name}`);
}

async function expectDenied(response, label) {
  const body = await responseJson(response);
  assert.ok(
    response.status === 401 || response.status === 403,
    `${label}: expected authorization denial, got ${response.status}: ${JSON.stringify(body)}`,
  );
}

async function firestoreTests(studentA, studentB, studentC) {
  const twentySkills = Array.from({ length: 20 }, (_, index) => `Skill ${index}`);
  await check('accepts 20 string skills in both lists', async () => {
    const response = await createProfile(studentA, profileFields({
      teachSkills: twentySkills,
      learnSkills: twentySkills,
      teachSkillKeys: twentySkills.map((skill) => skill.toLowerCase()),
      learnSkillKeys: twentySkills.map((skill) => skill.toLowerCase()),
      photoPath: 'https://lh3.googleusercontent.com/student-avatar',
    }));
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('rejects non-string teach skill entries', async () => {
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({
          teachSkills: [...twentySkills.slice(0, 19), 42],
          teachSkillKeys: [...twentySkills.slice(0, 19), '42'].map((skill) =>
            String(skill).toLowerCase(),
          ),
        }),
      ),
      'Non-string teach skill',
    );
  });

  await check('rejects non-string learn skill entries', async () => {
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({
          learnSkills: ['Design', false],
          learnSkillKeys: ['design', 'false'],
        }),
      ),
      'Non-string learn skill',
    );
  });

  await check('rejects skill lists larger than 20', async () => {
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({
          teachSkills: [...twentySkills, 'Skill 21'],
          teachSkillKeys: [...twentySkills, 'Skill 21'].map((skill) =>
            skill.toLowerCase(),
          ),
        }),
      ),
      'Oversized skill list',
    );
  });

  await check('accepts a valid profile with canonical skill keys', async () => {
    const response = await createProfile(studentB, profileFields());
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('rejects a profile skill key that does not match its label', async () => {
    await expectDenied(
      await createProfile(studentC, profileFields({ teachSkillKeys: ['python'] })),
      'Mismatched profile skill key',
    );
  });

  await check('rejects profile label and key list size mismatches', async () => {
    await expectDenied(
      await createProfile(studentC, profileFields({ teachSkillKeys: [] })),
      'Profile skill key size mismatch',
    );
  });

  await check('rejects profile skill labels longer than 60 characters', async () => {
    const label = 'a'.repeat(61);
    await expectDenied(
      await createProfile(studentC, profileFields({
        teachSkills: [label],
        teachSkillKeys: [label.toLowerCase()],
      })),
      'Overlong profile skill label',
    );
  });

  await check('rejects profile skill labels with double spaces', async () => {
    await expectDenied(
      await createProfile(studentC, profileFields({
        teachSkills: ['C++  Basics'],
        teachSkillKeys: ['c++  basics'],
      })),
      'Unclean profile skill label',
    );
  });

  await check('rejects disallowed characters in profile skill labels', async () => {
    await expectDenied(
      await createProfile(studentC, profileFields({
        teachSkills: ['Café'],
        teachSkillKeys: ['café'],
      })),
      'Disallowed profile skill character',
    );
  });

  await check('rejects the join delimiter in stored skill keys', async () => {
    await expectDenied(
      await createProfile(studentC, profileFields({
        teachSkillKeys: ['dart|design'],
      })),
      'Join delimiter inside skill key',
    );
  });

  await check('profile updates require valid paired skill keys', async () => {
    await expectDenied(
      await commit(studentB.token, [
        updateWrite('publicProfiles', studentB.uid, {
          teachSkillKeys: ['wrong'],
        }, { transforms: serverTimestampTransforms('updatedAt') }),
      ]),
      'Mismatched update skill key',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite('publicProfiles', studentB.uid, {
          learnSkillKeys: [],
        }, { transforms: serverTimestampTransforms('updatedAt') }),
      ]),
      'Update skill list size mismatch',
    );
  });

  await check('rejects non-list skill fields', async () => {
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({ learnSkills: 'Design' }),
      ),
      'Non-list skill field',
    );
  });

  await check('rejects malformed or oversized photo references', async () => {
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({ photoPath: 'file:///local/photo.png' }),
      ),
      'Unsupported photo scheme',
    );
    await expectDenied(
      await createProfile(
        studentB,
        profileFields({ photoPath: `https://example.test/${'x'.repeat(2050)}` }),
      ),
      'Oversized photo URL',
    );
  });

  await check('authenticated students can discover public profiles', async () => {
    const response = await getDocument('publicProfiles', studentA.uid, studentB.token);
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('unauthenticated users cannot discover public profiles', async () => {
    const response = await getDocument('publicProfiles', studentA.uid);
    await expectDenied(response, 'Anonymous profile read');
  });

  await check('students cannot modify another student profile', async () => {
    const response = await commit(studentB.token, [
      updateWrite(
        'publicProfiles',
        studentA.uid,
        { displayName: 'Changed by another student' },
      ),
    ]);
    await expectDenied(response, 'Cross-student profile update');
  });

  await check('owners can update their profile with a server timestamp', async () => {
    const response = await commit(studentA.token, [
      updateWrite(
        'publicProfiles',
        studentA.uid,
        { displayName: 'Updated Student' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('profile updates without a server timestamp are denied', async () => {
    const response = await commit(studentA.token, [
      updateWrite('publicProfiles', studentA.uid, {
        displayName: 'Invalid timestamp update',
      }),
    ]);
    await expectDenied(response, 'Missing updatedAt server timestamp');
  });

  await check('students cannot add public rating aggregates', async () => {
    const response = await commit(studentA.token, [
      updateWrite('publicProfiles', studentA.uid, { rating: 5, reviews: 99 }),
    ]);
    await expectDenied(response, 'Public aggregate update');
  });

  await check('students cannot change createdAt', async () => {
    const response = await commit(studentA.token, [
      updateWrite(
        'publicProfiles',
        studentA.uid,
        {},
        { transforms: serverTimestampTransforms('createdAt') },
      ),
    ]);
    await expectDenied(response, 'createdAt update');
  });

  await check('private account creation cannot inject aggregates', async () => {
    const response = await commit(studentB.token, [
      updateWrite(
        'users',
        studentB.uid,
        { email: 'student@example.test', rating: 5, reviews: 99 },
        { precondition: { exists: false } },
      ),
    ]);
    await expectDenied(response, 'Private aggregate creation');
  });

  await check('private account updates cannot modify aggregates', async () => {
    const createResponse = await commit(studentB.token, [
      updateWrite(
        'users',
        studentB.uid,
        { email: 'student@example.test' },
        { precondition: { exists: false } },
      ),
    ]);
    assert.equal(createResponse.status, 200);

    const updateResponse = await commit(studentB.token, [
      updateWrite('users', studentB.uid, { rating: 5, reviews: 99 }),
    ]);
    await expectDenied(updateResponse, 'Private aggregate update');
  });

  await check('private account documents are owner-only', async () => {
    const ownerRead = await getDocument('users', studentB.uid, studentB.token);
    const foreignRead = await getDocument('users', studentB.uid, studentA.token);
    const anonymousRead = await getDocument('users', studentB.uid);
    assert.equal(ownerRead.status, 200);
    await expectDenied(foreignRead, 'Cross-student private read');
    await expectDenied(anonymousRead, 'Anonymous private read');
  });

  await check('a failed multi-document migration write is atomic', async () => {
    const privateCreate = await commit(studentC.token, [
      updateWrite(
        'users',
        studentC.uid,
        { email: 'legacy@example.test' },
        { precondition: { exists: false } },
      ),
    ]);
    assert.equal(privateCreate.status, 200);

    const response = await commit(studentC.token, [
      updateWrite(
        'publicProfiles',
        studentC.uid,
        profileFields(),
        {
          transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
          precondition: { exists: false },
        },
      ),
      updateWrite('users', studentC.uid, { rating: 5 }),
    ]);
    await expectDenied(response, 'Migration with forbidden aggregate update');
    const candidate = await getDocument(
      'publicProfiles',
      studentC.uid,
      studentC.token,
    );
    assert.equal(candidate.status, 404);
  });

  await check('a repeated migration cannot replace a custom profile', async () => {
    const before = await getDocument(
      'publicProfiles',
      studentA.uid,
      studentA.token,
    );
    const beforeBody = await responseJson(before);
    const retry = await commit(studentA.token, [
      updateWrite(
        'publicProfiles',
        studentA.uid,
        profileFields({ displayName: 'Legacy replacement' }),
        {
          transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
          precondition: { exists: false },
        },
      ),
    ]);
    assert.equal(retry.status, 409);
    const after = await getDocument(
      'publicProfiles',
      studentA.uid,
      studentA.token,
    );
    const afterBody = await responseJson(after);
    assert.equal(
      afterBody.fields.displayName.stringValue,
      beforeBody.fields.displayName.stringValue,
    );
  });
}

async function swapRequestTests(studentA, studentB, studentC) {
  await check('prepares mutually compatible request profiles', async () => {
    for (const [user, teachSkills, learnSkills] of [
      [studentA, ['Dart'], ['Design']],
      [studentB, ['Design'], ['Dart']],
    ]) {
      const response = await commit(user.token, [
        updateWrite(
          'publicProfiles',
          user.uid,
          {
            teachSkills,
            learnSkills,
            teachSkillKeys: teachSkills.map((skill) => skill.toLowerCase()),
            learnSkillKeys: learnSkills.map((skill) => skill.toLowerCase()),
          },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]);
      assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
    }
  });

  const requestId = `request-${crypto.randomUUID()}`;
  const requestFields = {
    senderUid: studentA.uid,
    receiverUid: studentB.uid,
    offeredSkill: 'Dart',
    requestedSkill: 'Design',
    offeredSkillKey: 'dart',
    requestedSkillKey: 'design',
    message: 'Interested in exchanging skills?',
    status: 'pending',
  };
  const createRequest = async (token, fields, id = `request-${crypto.randomUUID()}`) =>
    commit(token, [
      updateWrite('swapRequests', id, fields, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]);

  await check('authenticated sender can create a valid request', async () => {
    const response = await createRequest(studentA.token, requestFields, requestId);
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('request reads are limited to sender and receiver', async () => {
    assert.equal((await getDocument('swapRequests', requestId, studentA.token)).status, 200);
    assert.equal((await getDocument('swapRequests', requestId, studentB.token)).status, 200);
    await expectDenied(
      await getDocument('swapRequests', requestId, studentC.token),
      'Non-participant request read',
    );
    await expectDenied(
      await getDocument('swapRequests', requestId),
      'Anonymous request read',
    );
  });

  await check('participant-constrained request queries are allowed', async () => {
    const incoming = await queryDocuments(
      'swapRequests',
      'receiverUid',
      studentB.uid,
      studentB.token,
    );
    const outgoing = await queryDocuments(
      'swapRequests',
      'senderUid',
      studentA.uid,
      studentA.token,
    );
    assert.equal(incoming.status, 200, await incoming.text());
    assert.equal(outgoing.status, 200, await outgoing.text());

    const unrestricted = await fetch(`${firestoreBase}:runQuery`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${studentA.token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        structuredQuery: { from: [{ collectionId: 'swapRequests' }] },
      }),
    });
    await expectDenied(unrestricted, 'Unrestricted request query');
  });

  await check('anonymous users cannot create requests', async () => {
    await expectDenied(
      await createRequest(null, requestFields),
      'Anonymous request create',
    );
  });

  await check('request creation rejects spoofing, self-requests, and missing profiles', async () => {
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        senderUid: studentB.uid,
      }),
      'Spoofed sender UID',
    );
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        receiverUid: studentA.uid,
      }),
      'Self request',
    );
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        receiverUid: studentC.uid,
      }),
      'Missing receiver profile',
    );
  });

  await check('request creation validates both profiles skill lists', async () => {
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        offeredSkill: 'Unavailable',
        offeredSkillKey: 'unavailable',
      }),
      'Offered skill not in both profiles',
    );
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        requestedSkill: 'Unavailable',
        requestedSkillKey: 'unavailable',
      }),
      'Requested skill not in both profiles',
    );
  });

  await check('request create rejects a key that does not match its label', async () => {
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        offeredSkillKey: 'python',
      }),
      'Mismatched request skill key',
    );
  });

  await check('request create rejects matching keys absent from profile lists', async () => {
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        offeredSkill: 'Python',
        offeredSkillKey: 'python',
      }),
      'Request skill key absent from profile lists',
    );
  });

  await check('request create requires skill keys', async () => {
    const { offeredSkillKey, requestedSkillKey, ...legacyShape } = requestFields;
    await expectDenied(
      await createRequest(studentA.token, legacyShape),
      'New request missing skill keys',
    );
  });

  await check('an old keyless request can still be accepted', async () => {
    const oldRequestId = `legacy-request-${crypto.randomUUID()}`;
    const seeded = await commit('owner', [
      updateWrite('swapRequests', oldRequestId, {
        senderUid: studentA.uid,
        receiverUid: studentB.uid,
        offeredSkill: 'Dart',
        requestedSkill: 'Design',
        status: 'pending',
      }, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]);
    assert.equal(seeded.status, 200, JSON.stringify(await responseJson(seeded)));
    const accepted = await commit(studentB.token, [
      updateWrite('swapRequests', oldRequestId, { status: 'accepted' }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);
    assert.equal(accepted.status, 200, JSON.stringify(await responseJson(accepted)));
  });

  await check('request creation validates status, fields, message, and timestamps', async () => {
    await expectDenied(
      await createRequest(studentA.token, { ...requestFields, status: 'accepted' }),
      'Non-pending initial status',
    );
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        privateEmail: 'not-allowed@example.test',
      }),
      'Unexpected request field',
    );
    await expectDenied(
      await createRequest(studentA.token, {
        ...requestFields,
        message: 'x'.repeat(501),
      }),
      'Oversized request message',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite('swapRequests', `request-${crypto.randomUUID()}`, requestFields, {
          precondition: { exists: false },
        }),
      ]),
      'Missing server timestamps',
    );
  });

  await check('only the receiver can accept a pending request', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Sender acceptance',
    );
    await expectDenied(
      await commit(studentC.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Third-party acceptance',
    );
    const accepted = await commit(studentB.token, [
      updateWrite(
        'swapRequests',
        requestId,
        { status: 'accepted' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(accepted.status, 200, JSON.stringify(await responseJson(accepted)));
  });

  await check('accepted requests cannot be answered or changed to an invalid status', async () => {
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'rejected' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Terminal status transition',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'cancelled' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Unknown status update',
    );
  });

  await check('status updates cannot mutate immutable request fields', async () => {
    const immutableChanges = [
      { senderUid: studentC.uid },
      { receiverUid: studentC.uid },
      { offeredSkill: 'Unavailable' },
      { requestedSkill: 'Unavailable' },
      { message: 'Changed message' },
    ];
    for (const fields of immutableChanges) {
      const pendingId = `request-${crypto.randomUUID()}`;
      const response = await createRequest(
        studentA.token,
        requestFields,
        pendingId,
      );
      assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
      await expectDenied(
        await commit(studentB.token, [
          updateWrite(
            'swapRequests',
            pendingId,
            { ...fields, status: 'accepted' },
            { transforms: serverTimestampTransforms('updatedAt') },
          ),
        ]),
        `Immutable field ${Object.keys(fields)[0]}`,
      );
    }

    const createdAtId = `request-${crypto.randomUUID()}`;
    const createdAtRequest = await createRequest(
      studentA.token,
      requestFields,
      createdAtId,
    );
    assert.equal(
      createdAtRequest.status,
      200,
      JSON.stringify(await responseJson(createdAtRequest)),
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'swapRequests',
          createdAtId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('createdAt', 'updatedAt') },
        ),
      ]),
      'createdAt mutation',
    );
  });

  await check('only the receiver can reject a separate pending request', async () => {
    const rejectedId = `request-${crypto.randomUUID()}`;
    const created = await createRequest(studentB.token, {
      senderUid: studentB.uid,
      receiverUid: studentA.uid,
      offeredSkill: 'Design',
      requestedSkill: 'Dart',
      offeredSkillKey: 'design',
      requestedSkillKey: 'dart',
      status: 'pending',
    }, rejectedId);
    assert.equal(created.status, 200, JSON.stringify(await responseJson(created)));

    const rejected = await commit(studentA.token, [
      updateWrite(
        'swapRequests',
        rejectedId,
        { status: 'rejected' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(rejected.status, 200, JSON.stringify(await responseJson(rejected)));
  });

  await check('request deletion is denied', async () => {
    await expectDenied(
      await commit(studentA.token, [deleteWrite('swapRequests', requestId)]),
      'Request deletion',
    );
  });

  return requestId;
}

async function chatTests(studentA, studentB, studentC, acceptedRequestId) {
  const participants = [studentA.uid, studentB.uid];

  async function createLinkedRequest(requestId, status = 'pending') {
    const response = await commit(studentA.token, [
      updateWrite(
        'swapRequests',
        requestId,
        {
          senderUid: studentA.uid,
          receiverUid: studentB.uid,
          offeredSkill: 'Dart',
          requestedSkill: 'Design',
          offeredSkillKey: 'dart',
          requestedSkillKey: 'design',
          status: 'pending',
        },
        {
          transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
          precondition: { exists: false },
        },
      ),
    ]);
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
    if (status === 'rejected') {
      const rejected = await commit(studentB.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'rejected' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]);
      assert.equal(rejected.status, 200, JSON.stringify(await responseJson(rejected)));
    }
    return requestId;
  }

  async function createConversation(
    token,
    documentId,
    fields = {},
    { timestamps = true } = {},
  ) {
    return commit(token, [
      updateWrite(
        'conversations',
        documentId,
        {
          requestId: documentId,
          participantUids: participants,
          ...fields,
        },
        {
          ...(timestamps
            ? {
                transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
              }
            : {}),
          precondition: { exists: false },
        },
      ),
    ]);
  }

  async function createMessage(
    token,
    conversationId,
    messageId,
    fields = {},
    { timestamps = true } = {},
  ) {
    return commit(token, [
      updateWrite(
        `conversations/${conversationId}/messages`,
        messageId,
        {
          senderUid: studentA.uid,
          text: 'Hello from the emulator.',
          ...fields,
        },
        {
          ...(timestamps
            ? { transforms: serverTimestampTransforms('createdAt') }
            : {}),
          precondition: { exists: false },
        },
      ),
    ]);
  }

  await check('participants can check for an uncreated accepted conversation', async () => {
    const response = await getDocument(
      'conversations',
      acceptedRequestId,
      studentA.token,
    );
    assert.equal(response.status, 404, await response.text());
  });

  await check('conversation creation requires accepted request and exact linkage', async () => {
    const pendingId = await createLinkedRequest(
      `chat-pending-${crypto.randomUUID()}`,
    );
    const rejectedId = await createLinkedRequest(
      `chat-rejected-${crypto.randomUUID()}`,
      'rejected',
    );

    await expectDenied(
      await createConversation(studentA.token, pendingId),
      'Pending request conversation',
    );
    await expectDenied(
      await createConversation(studentA.token, rejectedId),
      'Rejected request conversation',
    );
    await expectDenied(
      await createConversation(studentA.token, `missing-${crypto.randomUUID()}`),
      'Missing request conversation',
    );
    await expectDenied(
      await createConversation(studentA.token, acceptedRequestId, {
        requestId: 'different-request-id',
      }),
      'Mismatched conversation request ID',
    );
  });

  await check('conversation creation rejects invalid and spoofed participant lists', async () => {
    for (const invalidParticipants of [
      [studentA.uid],
      [studentA.uid, studentC.uid],
      [studentA.uid, studentB.uid, studentC.uid],
      [studentA.uid, studentA.uid],
      [studentB.uid, studentA.uid],
    ]) {
      await expectDenied(
        await createConversation(
          studentA.token,
          acceptedRequestId,
          { participantUids: invalidParticipants },
        ),
        'Invalid conversation participants',
      );
    }
    await expectDenied(
      await createConversation(studentA.token, acceptedRequestId, {
        privateEmail: 'not-allowed@example.test',
      }),
      'Private conversation fields',
    );
  });

  await check('only authenticated request participants can create conversations', async () => {
    await expectDenied(
      await createConversation(null, acceptedRequestId),
      'Anonymous conversation creation',
    );
    await expectDenied(
      await createConversation(studentC.token, acceptedRequestId),
      'Non-participant conversation creation',
    );
  });

  await check('conversation timestamps must be server timestamps', async () => {
    await expectDenied(
      await createConversation(
        studentA.token,
        acceptedRequestId,
        {
          createdAt: new Date(),
          updatedAt: new Date(),
        },
        { timestamps: false },
      ),
      'Client-supplied conversation timestamps',
    );
  });

  await check('accepted request participant can create its linked conversation once', async () => {
    const response = await createConversation(
      studentA.token,
      acceptedRequestId,
    );
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));

    const duplicate = await createConversation(
      studentB.token,
      acceptedRequestId,
    );
    assert.notEqual(duplicate.status, 200);
  });

  await check('conversation reads and queries are participant-only', async () => {
    const arrayQueryProbe = await queryArrayContainsDocuments(
      'publicProfiles',
      'teachSkills',
      'Dart',
      studentA.token,
    );
    const arrayQueryProbeBody = await responseJson(arrayQueryProbe);
    assert.ok(
      arrayQueryProbeBody.some(
        (row) => row.document?.name.endsWith(`/${studentA.uid}`),
      ),
      JSON.stringify(arrayQueryProbeBody),
    );

    const stored = await responseJson(
      await getDocument('conversations', acceptedRequestId, studentA.token),
    );
    const storedParticipants = stored.fields.participantUids.arrayValue.values
      .map((value) => value.stringValue);
    assert.deepEqual(storedParticipants, participants);

    assert.equal(
      (
        await getDocument(
          'conversations',
          acceptedRequestId,
          studentA.token,
        )
      ).status,
      200,
    );
    assert.equal(
      (
        await getDocument(
          'conversations',
          acceptedRequestId,
          studentB.token,
        )
      ).status,
      200,
    );
    await expectDenied(
      await getDocument(
        'conversations',
        acceptedRequestId,
        studentC.token,
      ),
      'Non-participant conversation read',
    );
    await expectDenied(
      await getDocument('conversations', acceptedRequestId),
      'Anonymous conversation read',
    );

    for (const user of [studentA, studentB]) {
      const filtered = await queryArrayContainsDocuments(
        'conversations',
        'participantUids',
        user.uid,
        user.token,
      );
      assert.equal(
        filtered.status,
        200,
        `${user.uid}: ${await filtered.text()}`,
      );
    }
    const unrestricted = await fetch(`${firestoreBase}:runQuery`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${studentA.token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        structuredQuery: { from: [{ collectionId: 'conversations' }] },
      }),
    });
    await expectDenied(unrestricted, 'Unrestricted conversation query');
  });

  const messageId = `message-${crypto.randomUUID()}`;
  await check('conversation participant can create a server-timestamped message', async () => {
    const response = await createMessage(
      studentA.token,
      acceptedRequestId,
      messageId,
    );
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('an existing message ID cannot overwrite its original message', async () => {
    const duplicate = await commit(studentA.token, [
      updateWrite(
        `conversations/${acceptedRequestId}/messages`,
        messageId,
        {
          senderUid: studentA.uid,
          text: 'Replacement text must not be stored.',
        },
        { transforms: serverTimestampTransforms('createdAt') },
      ),
    ]);
    await expectDenied(duplicate, 'Duplicate message ID update');

    const stored = await responseJson(
      await getDocument(
        `conversations/${acceptedRequestId}/messages`,
        messageId,
        studentA.token,
      ),
    );
    assert.equal(stored.fields.text.stringValue, 'Hello from the emulator.');
  });

  await check('conversation message accepts the maximum supported text length', async () => {
    const response = await createMessage(
      studentA.token,
      acceptedRequestId,
      `maximum-${crypto.randomUUID()}`,
      { text: 'x'.repeat(2000) },
    );
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
  });

  await check('messages are readable only by conversation participants', async () => {
    assert.equal(
      (
        await getDocument(
          `conversations/${acceptedRequestId}/messages`,
          messageId,
          studentA.token,
        )
      ).status,
      200,
    );
    const senderQuery = await querySubcollection(
      `conversations/${acceptedRequestId}`,
      'messages',
      studentA.token,
    );
    const receiverQuery = await querySubcollection(
      `conversations/${acceptedRequestId}`,
      'messages',
      studentB.token,
    );
    assert.equal(senderQuery.status, 200, await senderQuery.text());
    assert.equal(receiverQuery.status, 200, await receiverQuery.text());
    await expectDenied(
      await querySubcollection(
        `conversations/${acceptedRequestId}`,
        'messages',
        studentC.token,
      ),
      'Non-participant message query',
    );
    assert.equal(
      (
        await getDocument(
          `conversations/${acceptedRequestId}/messages`,
          messageId,
          studentB.token,
        )
      ).status,
      200,
    );
    await expectDenied(
      await getDocument(
        `conversations/${acceptedRequestId}/messages`,
        messageId,
        studentC.token,
      ),
      'Non-participant message read',
    );
    await expectDenied(
      await getDocument(
        `conversations/${acceptedRequestId}/messages`,
        messageId,
      ),
      'Anonymous message read',
    );
  });

  await check('messages reject sender spoofing, malformed text, and client timestamps', async () => {
    const invalidMessages = [
      { senderUid: studentB.uid },
      { text: '' },
      { text: '   ' },
      { text: ' leading space' },
      { text: 'trailing space ' },
      { text: '\nleading newline' },
      { text: 'trailing newline\n' },
      { text: 'x'.repeat(2001) },
      { privateEmail: 'not-allowed@example.test' },
    ];
    for (const fields of invalidMessages) {
      await expectDenied(
        await createMessage(
          studentA.token,
          acceptedRequestId,
          `invalid-${crypto.randomUUID()}`,
          fields,
        ),
        'Invalid conversation message',
      );
    }
    await expectDenied(
      await createMessage(
        studentA.token,
        acceptedRequestId,
        `client-time-${crypto.randomUUID()}`,
        { createdAt: new Date() },
        { timestamps: false },
      ),
      'Client-supplied message timestamp',
    );
    await expectDenied(
      await createMessage(
        studentC.token,
        acceptedRequestId,
        `outsider-${crypto.randomUUID()}`,
        { senderUid: studentC.uid },
      ),
      'Non-participant message creation',
    );
    await expectDenied(
      await createMessage(
        null,
        acceptedRequestId,
        `anonymous-${crypto.randomUUID()}`,
      ),
      'Anonymous message creation',
    );
  });

  await check('messages and conversations cannot be updated or deleted by clients', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          `conversations/${acceptedRequestId}/messages`,
          messageId,
          { text: 'Changed message.' },
        ),
      ]),
      'Message update',
    );
    await expectDenied(
      await commit(studentA.token, [
        deleteWrite(`conversations/${acceptedRequestId}/messages`, messageId),
      ]),
      'Message deletion',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite('conversations', acceptedRequestId, {
          participantUids: [studentA.uid, studentC.uid],
        }),
      ]),
      'Conversation update',
    );
    await expectDenied(
      await commit(studentA.token, [
        deleteWrite('conversations', acceptedRequestId),
      ]),
      'Conversation deletion',
    );
  });
}

async function scheduledSessionTests(
  studentA,
  studentB,
  studentC,
  acceptedRequestId,
) {
  const participants = [studentA.uid, studentB.uid];

  async function createLinkedRequest(requestId, status = 'pending') {
    const response = await commit(studentA.token, [
      updateWrite(
        'swapRequests',
        requestId,
        {
          senderUid: studentA.uid,
          receiverUid: studentB.uid,
          offeredSkill: 'Dart',
          requestedSkill: 'Design',
          offeredSkillKey: 'dart',
          requestedSkillKey: 'design',
          status: 'pending',
        },
        {
          transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
          precondition: { exists: false },
        },
      ),
    ]);
    assert.equal(response.status, 200, JSON.stringify(await responseJson(response)));
    if (status === 'rejected') {
      const rejected = await commit(studentB.token, [
        updateWrite(
          'swapRequests',
          requestId,
          { status: 'rejected' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]);
      assert.equal(rejected.status, 200, JSON.stringify(await responseJson(rejected)));
    }
  }

  async function createSession(
    token,
    requestId,
    sessionId,
    fields = {},
    { timestamps = true } = {},
  ) {
    return commit(token, [
      updateWrite(
        'scheduledSessions',
        sessionId,
        {
          requestId,
          participantUids: participants,
          proposedByUid: studentA.uid,
          startsAt: new Date(Date.now() + 3 * 24 * 60 * 60 * 1000),
          durationMinutes: 60,
          status: 'pending',
          ...fields,
        },
        {
          ...(timestamps
            ? {
                transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
              }
            : {}),
          precondition: { exists: false },
        },
      ),
    ]);
  }

  await check('only accepted request participants can create valid sessions', async () => {
    const pendingRequestId = `session-pending-${crypto.randomUUID()}`;
    const rejectedRequestId = `session-rejected-${crypto.randomUUID()}`;
    await createLinkedRequest(pendingRequestId);
    await createLinkedRequest(rejectedRequestId, 'rejected');

    await expectDenied(
      await createSession(
        studentA.token,
        pendingRequestId,
        `session-${crypto.randomUUID()}`,
      ),
      'Pending request session',
    );
    await expectDenied(
      await createSession(
        studentA.token,
        rejectedRequestId,
        `session-${crypto.randomUUID()}`,
      ),
      'Rejected request session',
    );
    await expectDenied(
      await createSession(
        studentC.token,
        acceptedRequestId,
        `session-${crypto.randomUUID()}`,
      ),
      'Non-participant session creation',
    );
    await expectDenied(
      await createSession(
        studentA.token,
        acceptedRequestId,
        `session-${crypto.randomUUID()}`,
        { proposedByUid: studentB.uid },
      ),
      'Spoofed session proposer',
    );
  });

  await check('session creation validates request linkage, participants, time, and fields', async () => {
    const invalidCases = [
      { participantUids: [studentA.uid, studentC.uid] },
      { participantUids: [studentA.uid] },
      { requestId: `missing-${crypto.randomUUID()}` },
      { startsAt: new Date(Date.now() - 60 * 1000) },
      { durationMinutes: 0 },
      { durationMinutes: 241 },
      { notes: 'x'.repeat(501) },
      { status: 'accepted' },
      { privateEmail: 'not-allowed@example.test' },
      { rescheduledFromSessionId: 'missing-session' },
    ];
    for (const fields of invalidCases) {
      await expectDenied(
        await createSession(
          studentA.token,
          acceptedRequestId,
          `invalid-session-${crypto.randomUUID()}`,
          fields,
        ),
        'Invalid scheduled session',
      );
    }
    await expectDenied(
      await createSession(
        studentA.token,
        acceptedRequestId,
        `client-time-${crypto.randomUUID()}`,
        {},
        { timestamps: false },
      ),
      'Client-supplied session timestamps',
    );
    await expectDenied(
      await createSession(
        null,
        acceptedRequestId,
        `anonymous-session-${crypto.randomUUID()}`,
      ),
      'Anonymous session creation',
    );
  });

  const originalSessionId = `accepted-session-${crypto.randomUUID()}`;
  await check('participants can read sessions using participant-filtered queries', async () => {
    const created = await createSession(
      studentA.token,
      acceptedRequestId,
      originalSessionId,
    );
    assert.equal(created.status, 200, JSON.stringify(await responseJson(created)));

    for (const user of [studentA, studentB]) {
      assert.equal(
        (
          await getDocument('scheduledSessions', originalSessionId, user.token)
        ).status,
        200,
      );
      const filtered = await queryArrayContainsDocuments(
        'scheduledSessions',
        'participantUids',
        user.uid,
        user.token,
      );
      assert.equal(filtered.status, 200, await filtered.text());
    }
    await expectDenied(
      await getDocument('scheduledSessions', originalSessionId, studentC.token),
      'Non-participant session read',
    );
    await expectDenied(
      await getDocument('scheduledSessions', originalSessionId),
      'Anonymous session read',
    );
    const unrestricted = await fetch(`${firestoreBase}:runQuery`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${studentA.token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: 'scheduledSessions' }],
        },
      }),
    });
    await expectDenied(unrestricted, 'Unrestricted session query');
  });

  await check('only the non-proposer can accept, and pending proposals can be declined', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'scheduledSessions',
          originalSessionId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Proposer accepting own session',
    );

    const accepted = await commit(studentB.token, [
      updateWrite(
        'scheduledSessions',
        originalSessionId,
        { status: 'accepted' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(accepted.status, 200, JSON.stringify(await responseJson(accepted)));

    const declineId = `declined-session-${crypto.randomUUID()}`;
    const pending = await createSession(
      studentA.token,
      acceptedRequestId,
      declineId,
    );
    assert.equal(pending.status, 200, JSON.stringify(await responseJson(pending)));
    const declined = await commit(studentB.token, [
      updateWrite(
        'scheduledSessions',
        declineId,
        { status: 'declined' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(declined.status, 200, JSON.stringify(await responseJson(declined)));
  });

  await check('rescheduling keeps the accepted slot until the replacement is accepted atomically', async () => {
    const replacementId = `replacement-session-${crypto.randomUUID()}`;
    const created = await createSession(
      studentA.token,
      acceptedRequestId,
      replacementId,
      { rescheduledFromSessionId: originalSessionId },
    );
    assert.equal(created.status, 200, JSON.stringify(await responseJson(created)));

    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'scheduledSessions',
          replacementId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Replacement accepted without cancelling old slot',
    );
    const unchangedOriginal = await responseJson(
      await getDocument('scheduledSessions', originalSessionId, studentA.token),
    );
    assert.equal(unchangedOriginal.fields.status.stringValue, 'accepted');

    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'scheduledSessions',
          originalSessionId,
          { status: 'cancelled' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
        updateWrite(
          'scheduledSessions',
          replacementId,
          {
            status: 'accepted',
            participantUids: [studentA.uid, studentC.uid],
          },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Invalid replacement write rolls back old-session cancellation',
    );
    const unchangedAfterInvalidReplacement = await responseJson(
      await getDocument('scheduledSessions', originalSessionId, studentA.token),
    );
    assert.equal(
      unchangedAfterInvalidReplacement.fields.status.stringValue,
      'accepted',
    );

    const replaced = await commit(studentB.token, [
      updateWrite(
        'scheduledSessions',
        originalSessionId,
        { status: 'cancelled' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
      updateWrite(
        'scheduledSessions',
        replacementId,
        { status: 'accepted' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(replaced.status, 200, JSON.stringify(await responseJson(replaced)));
    const previous = await responseJson(
      await getDocument('scheduledSessions', originalSessionId, studentA.token),
    );
    const replacement = await responseJson(
      await getDocument('scheduledSessions', replacementId, studentB.token),
    );
    assert.equal(previous.fields.status.stringValue, 'cancelled');
    assert.equal(replacement.fields.status.stringValue, 'accepted');
  });

  await check('only participants can cancel accepted sessions; session data is immutable and undeletable', async () => {
    const sessionId = `cancellable-session-${crypto.randomUUID()}`;
    const created = await createSession(
      studentA.token,
      acceptedRequestId,
      sessionId,
    );
    assert.equal(created.status, 200, JSON.stringify(await responseJson(created)));
    const accepted = await commit(studentB.token, [
      updateWrite(
        'scheduledSessions',
        sessionId,
        { status: 'accepted' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(accepted.status, 200, JSON.stringify(await responseJson(accepted)));

    await expectDenied(
      await commit(studentC.token, [
        updateWrite(
          'scheduledSessions',
          sessionId,
          { status: 'cancelled' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Non-participant cancellation',
    );
    const cancelled = await commit(studentA.token, [
      updateWrite(
        'scheduledSessions',
        sessionId,
        { status: 'cancelled' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(cancelled.status, 200, JSON.stringify(await responseJson(cancelled)));

    await expectDenied(
      await commit(studentA.token, [
        updateWrite('scheduledSessions', sessionId, {
          participantUids: [studentA.uid, studentC.uid],
        }),
      ]),
      'Session participant mutation',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'scheduledSessions',
          sessionId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Cancelled session cannot be re-accepted',
    );
    await expectDenied(
      await commit(studentA.token, [
        deleteWrite('scheduledSessions', sessionId),
      ]),
      'Session deletion',
    );
  });

  await check('invalid session status transitions and immutable-field changes are denied', async () => {
    const pendingId = `invalid-pending-transition-${crypto.randomUUID()}`;
    const pending = await createSession(
      studentA.token,
      acceptedRequestId,
      pendingId,
    );
    assert.equal(pending.status, 200, JSON.stringify(await responseJson(pending)));
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'scheduledSessions',
          pendingId,
          { status: 'cancelled' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Pending session cannot be cancelled',
    );

    const declinedId = `invalid-declined-transition-${crypto.randomUUID()}`;
    const declinedCreate = await createSession(
      studentA.token,
      acceptedRequestId,
      declinedId,
    );
    assert.equal(
      declinedCreate.status,
      200,
      JSON.stringify(await responseJson(declinedCreate)),
    );
    const decline = await commit(studentB.token, [
      updateWrite(
        'scheduledSessions',
        declinedId,
        { status: 'declined' },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(decline.status, 200, JSON.stringify(await responseJson(decline)));
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'scheduledSessions',
          declinedId,
          { status: 'accepted' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Declined session cannot be re-accepted',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'scheduledSessions',
          declinedId,
          { status: 'cancelled' },
          { transforms: serverTimestampTransforms('updatedAt') },
        ),
      ]),
      'Declined session cannot be cancelled',
    );

    const immutableFields = [
      { requestId: `other-${crypto.randomUUID()}` },
      { proposedByUid: studentB.uid },
      { participantUids: [studentA.uid, studentC.uid] },
      { startsAt: new Date(Date.now() + 5 * 24 * 60 * 60 * 1000) },
      { durationMinutes: 90 },
      { notes: 'Changed after proposal.' },
      { rescheduledFromSessionId: `other-${crypto.randomUUID()}` },
    ];
    for (const [index, fields] of immutableFields.entries()) {
      const sessionId = `immutable-session-${index}-${crypto.randomUUID()}`;
      const created = await createSession(
        studentA.token,
        acceptedRequestId,
        sessionId,
      );
      assert.equal(created.status, 200, JSON.stringify(await responseJson(created)));
      await expectDenied(
        await commit(studentB.token, [
          updateWrite(
            'scheduledSessions',
            sessionId,
            { ...fields, status: 'accepted' },
            { transforms: serverTimestampTransforms('updatedAt') },
          ),
        ]),
        `Immutable session field mutation ${index}`,
      );
    }
  });
}

async function storageRequest(path, { token, method = 'GET', body, contentType } = {}) {
  const url =
    `${storageBase}/b/${storageBucket}/o/${encodeURIComponent(path)}` +
    (method === 'GET' ? '?alt=media' : '');
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  if (contentType) headers['Content-Type'] = contentType;
  return fetch(url, { method, headers, body });
}

async function uploadStorageObject(path, token, body, contentType) {
  return fetch(
    `${storageBase}/b/${storageBucket}/o?uploadType=media&name=${encodeURIComponent(path)}`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': contentType,
      },
      body,
    },
  );
}

async function storageTests(studentA, studentB) {
  const photoPath = `profile_photos/${studentA.uid}/avatar`;
  const smallImage = Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lS8AAAAASUVORK5CYII=',
    'base64',
  );

  await check('owner can upload their profile photo', async () => {
    const response = await uploadStorageObject(
      photoPath,
      studentA.token,
      smallImage,
      'image/png',
    );
    assert.ok(response.status === 200 || response.status === 201);
  });

  await check('another authenticated student can read profile photos', async () => {
    const response = await storageRequest(photoPath, { token: studentB.token });
    assert.equal(response.status, 200);
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), smallImage);
  });

  await check('unauthenticated users cannot read profile photos', async () => {
    const response = await storageRequest(photoPath);
    await expectDenied(response, 'Anonymous photo read');
  });

  await check('students cannot upload or delete another profile photo', async () => {
    const upload = await uploadStorageObject(
      photoPath,
      studentB.token,
      smallImage,
      'image/png',
    );
    await expectDenied(upload, 'Foreign photo upload');

    const deletion = await storageRequest(photoPath, {
      token: studentB.token,
      method: 'DELETE',
    });
    await expectDenied(deletion, 'Foreign photo deletion');
  });

  await check('Storage rejects non-image and oversized uploads', async () => {
    const wrongType = await uploadStorageObject(
      `profile_photos/${studentB.uid}/avatar`,
      studentB.token,
      Buffer.from('not an image'),
      'text/plain',
    );
    await expectDenied(wrongType, 'Non-image upload');

    const oversized = await uploadStorageObject(
      `profile_photos/${studentB.uid}/avatar`,
      studentB.token,
      Buffer.alloc(5 * 1024 * 1024 + 1),
      'image/png',
    );
    await expectDenied(oversized, 'Oversized photo upload');
  });

  await check('owner can delete their own profile photo', async () => {
    const response = await storageRequest(photoPath, {
      token: studentA.token,
      method: 'DELETE',
    });
    assert.ok(response.status === 200 || response.status === 204);
  });
}

async function unverifiedAccessTests(user, verifiedPeer, acceptedRequestId) {
  const messageId = `unverified-probe-${crypto.randomUUID()}`;
  const sessionId = `unverified-probe-${crypto.randomUUID()}`;
  const conversationId = `unverified-probe-${crypto.randomUUID()}`;
  const requestId = `unverified-probe-${crypto.randomUUID()}`;
  const photoPath = `profile_photos/${user.uid}/avatar`;
  const probe = Buffer.from('probe');

  const seedPhoto = await uploadStorageObject(photoPath, user.token, probe, 'image/png');
  assert.ok(seedPhoto.status === 200 || seedPhoto.status === 201, await seedPhoto.text());

  const seedMessage = await commit(user.token, [
    updateWrite(
      `conversations/${acceptedRequestId}/messages`,
      messageId,
      { senderUid: user.uid, text: 'Seed message.' },
      {
        transforms: serverTimestampTransforms('createdAt'),
        precondition: { exists: false },
      },
    ),
  ]);
  assert.equal(seedMessage.status, 200, await seedMessage.text());

  const seedSession = await commit(user.token, [
    updateWrite(
      'scheduledSessions',
      sessionId,
      {
        requestId: acceptedRequestId,
        participantUids: [user.uid, verifiedPeer.uid],
        proposedByUid: user.uid,
        startsAt: new Date(Date.now() + 24 * 60 * 60 * 1000),
        durationMinutes: 60,
        status: 'pending',
      },
      {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      },
    ),
  ]);
  assert.equal(seedSession.status, 200, await seedSession.text());

  await setEmailVerified(user, false);

  await check('unverified account is denied direct reads and lists on every protected Firestore path', async () => {
    for (const [collection, id] of [
      ['publicProfiles', user.uid],
      ['users', user.uid],
      ['swapRequests', acceptedRequestId],
      ['conversations', acceptedRequestId],
      ['scheduledSessions', sessionId],
    ]) {
      await expectDenied(await getDocument(collection, id, user.token), `${collection} get`);
      await expectDenied(await queryDocuments(collection, 'uid', user.uid, user.token), `${collection} list`);
    }
    await expectDenied(
      await getDocument(
        `conversations/${acceptedRequestId}/messages`,
        messageId,
        user.token,
      ),
      'messages get',
    );
    await expectDenied(
      await querySubcollection(`conversations/${acceptedRequestId}`, 'messages', user.token),
      'messages list',
    );
  });

  await check('unverified account is denied direct creates, updates, and deletes on every protected Firestore path', async () => {
    const profile = profileFields();
    const writeCases = [
      ['publicProfiles', user.uid, profile],
      ['users', user.uid, { email: 'unverified@example.test' }],
      ['swapRequests', requestId, {
        senderUid: user.uid,
        receiverUid: verifiedPeer.uid,
        offeredSkill: 'Dart',
        requestedSkill: 'Design',
        offeredSkillKey: 'dart',
        requestedSkillKey: 'design',
        status: 'pending',
      }],
      ['conversations', conversationId, {
        requestId: conversationId,
        participantUids: [user.uid, verifiedPeer.uid],
      }],
      [`conversations/${acceptedRequestId}/messages`, `create-${messageId}`, {
        senderUid: user.uid,
        text: 'Denied message.',
      }],
      ['scheduledSessions', `create-${sessionId}`, {
        requestId: acceptedRequestId,
        participantUids: [user.uid, verifiedPeer.uid],
        proposedByUid: user.uid,
        startsAt: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000),
        durationMinutes: 60,
        status: 'pending',
      }],
    ];
    for (const [collection, id, fields] of writeCases) {
      await expectDenied(
        await commit(user.token, [updateWrite(collection, id, fields, {
          transforms: serverTimestampTransforms(
            ...(collection === 'publicProfiles' ? ['createdAt'] : []),
            ...(collection.includes('messages') ? ['createdAt'] : ['createdAt', 'updatedAt']),
          ),
          precondition: { exists: false },
        })]),
        `${collection} create`,
      );
    }

    for (const [collection, id, fields] of [
      ['publicProfiles', user.uid, { displayName: 'Blocked' }],
      ['users', user.uid, { email: 'blocked@example.test' }],
      ['swapRequests', acceptedRequestId, { status: 'rejected' }],
      ['conversations', acceptedRequestId, { updatedAt: new Date() }],
      [`conversations/${acceptedRequestId}/messages`, messageId, { text: 'Blocked' }],
      ['scheduledSessions', sessionId, { status: 'declined' }],
    ]) {
      await expectDenied(
        await commit(user.token, [updateWrite(collection, id, fields, {
          transforms: serverTimestampTransforms('updatedAt'),
        })]),
        `${collection} update`,
      );
    }

    for (const [collection, id] of [
      ['publicProfiles', user.uid],
      ['users', user.uid],
      ['swapRequests', acceptedRequestId],
      ['conversations', acceptedRequestId],
      [`conversations/${acceptedRequestId}/messages`, messageId],
      ['scheduledSessions', sessionId],
    ]) {
      await expectDenied(
        await commit(user.token, [deleteWrite(collection, id)]),
        `${collection} delete`,
      );
    }
  });

  await check('unverified account is denied profile photo read and all writes', async () => {
    await expectDenied(await storageRequest(photoPath, { token: user.token }), 'photo read');
    await expectDenied(await uploadStorageObject(photoPath, user.token, probe, 'image/png'), 'photo create');
    await expectDenied(await uploadStorageObject(photoPath, user.token, probe, 'image/png'), 'photo update');
    await expectDenied(await storageRequest(photoPath, { token: user.token, method: 'DELETE' }), 'photo delete');
  });

  await setEmailVerified(user, true);
  await check('verified account retains owner and participant access after re-verification', async () => {
    assert.equal((await getDocument('publicProfiles', user.uid, user.token)).status, 200);
    assert.equal((await getDocument('conversations', acceptedRequestId, user.token)).status, 200);
    assert.equal((await getDocument('conversations/' + acceptedRequestId + '/messages', messageId, user.token)).status, 200);
    const update = await commit(user.token, [
      updateWrite('publicProfiles', user.uid, { displayName: 'Still verified' }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);
    assert.equal(update.status, 200, await update.text());
  });
}

async function sessionRatingTests(studentA, studentB, studentC, acceptedRequestId) {
  const completedSessionId = `completed-session-${crypto.randomUUID().slice(0, 8)}`;
  const upcomingSessionId = `upcoming-session-${crypto.randomUUID().slice(0, 8)}`;
  const pastStart = new Date(Date.now() - 3 * 60 * 60 * 1000);
  const futureStart = new Date(Date.now() + 3 * 60 * 60 * 1000);

  // Seed a completed accepted session and an upcoming accepted session using Emulator Admin ('owner').
  const seed = await commit('owner', [
    updateWrite('scheduledSessions', completedSessionId, {
      requestId: acceptedRequestId,
      participantUids: [studentA.uid, studentB.uid],
      proposedByUid: studentA.uid,
      startsAt: pastStart,
      durationMinutes: 60,
      status: 'accepted',
      createdAt: new Date(pastStart.getTime() - 3600000),
      updatedAt: new Date(pastStart.getTime() - 3600000),
    }),
    updateWrite('scheduledSessions', upcomingSessionId, {
      requestId: acceptedRequestId,
      participantUids: [studentA.uid, studentB.uid],
      proposedByUid: studentA.uid,
      startsAt: futureStart,
      durationMinutes: 60,
      status: 'accepted',
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  ]);
  assert.equal(seed.status, 200, await seed.text());

  const ratingDocIdA = `${completedSessionId}_${studentA.uid}`;
  const validRatingFields = (overrides = {}) => ({
    sessionId: completedSessionId,
    requestId: acceptedRequestId,
    reviewerUid: studentA.uid,
    revieweeUid: studentB.uid,
    rating: 5,
    comment: 'Super clear explanation and helpful examples.',
    ...overrides,
  });

  await check('participant can submit a valid rating for a completed accepted session', async () => {
    const create = await commit(studentA.token, [
      updateWrite('sessionRatings', ratingDocIdA, validRatingFields(), {
        transforms: serverTimestampTransforms('createdAt'),
        precondition: { exists: false },
      }),
    ]);
    assert.equal(create.status, 200, await create.text());

    const readByOther = await getDocument('sessionRatings', ratingDocIdA, studentC.token);
    assert.equal(readByOther.status, 200, await readByOther.text());

    const queryByReviewee = await queryDocuments(
      'sessionRatings',
      'revieweeUid',
      studentB.uid,
      studentC.token,
    );
    assert.equal(queryByReviewee.status, 200, await queryByReviewee.text());
  });

  await check('session ratings are immutable and cannot be updated or deleted', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite('sessionRatings', ratingDocIdA, { rating: 1 }),
      ]),
      'rating update',
    );
    await expectDenied(
      await commit(studentA.token, [deleteWrite('sessionRatings', ratingDocIdA)]),
      'rating delete',
    );
  });

  await check('denies rating an upcoming incomplete session', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'sessionRatings',
          `${upcomingSessionId}_${studentA.uid}`,
          validRatingFields({ sessionId: upcomingSessionId }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'upcoming session rating',
    );
  });

  await check('denies non-participant, spoofed reviewer, self-rating, wrong doc ID, and invalid payload', async () => {
    await expectDenied(
      await commit(studentC.token, [
        updateWrite(
          'sessionRatings',
          `${completedSessionId}_${studentC.uid}`,
          validRatingFields({ reviewerUid: studentC.uid }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'non-participant rating',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'sessionRatings',
          `${completedSessionId}_${studentB.uid}`,
          validRatingFields({
            reviewerUid: studentB.uid,
            revieweeUid: studentB.uid,
          }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'self-rating',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'sessionRatings',
          'arbitrary-doc-id',
          validRatingFields({
            reviewerUid: studentB.uid,
            revieweeUid: studentA.uid,
          }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'mismatched doc id',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'sessionRatings',
          `${completedSessionId}_${studentB.uid}`,
          validRatingFields({
            reviewerUid: studentB.uid,
            revieweeUid: studentA.uid,
            rating: 6,
          }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'out-of-range rating',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'sessionRatings',
          `${completedSessionId}_${studentB.uid}`,
          validRatingFields({
            reviewerUid: studentB.uid,
            revieweeUid: studentA.uid,
            comment: 'x'.repeat(501),
          }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'oversized comment',
    );
  });

  await check('unauthenticated user is denied reading or creating session ratings', async () => {
    await expectDenied(
      await getDocument('sessionRatings', ratingDocIdA, null),
      'unauthenticated rating get',
    );
    await expectDenied(
      await commit(null, [
        updateWrite(
          'sessionRatings',
          `${completedSessionId}_anon`,
          validRatingFields({ reviewerUid: 'anon' }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'unauthenticated rating create',
    );
  });

  await check('participant can submit one immutable rating directly for an accepted swap', async () => {
    const swapSessionId = `swap_${acceptedRequestId}`;
    const swapRatingIdA = `${swapSessionId}_${studentA.uid}`;
    const validSwapRating = (overrides = {}) => ({
      sessionId: swapSessionId,
      requestId: acceptedRequestId,
      reviewerUid: studentA.uid,
      revieweeUid: studentB.uid,
      rating: 5,
      comment: 'Awesome skill swap!',
      ...overrides,
    });

    const create = await commit(studentA.token, [
      updateWrite('sessionRatings', swapRatingIdA, validSwapRating(), {
        transforms: serverTimestampTransforms('createdAt'),
        precondition: { exists: false },
      }),
    ]);
    assert.equal(create.status, 200, await create.text());

    await expectDenied(
      await commit(studentA.token, [
        updateWrite('sessionRatings', swapRatingIdA, { rating: 2 }),
      ]),
      'swap rating update',
    );
    await expectDenied(
      await commit(studentA.token, [deleteWrite('sessionRatings', swapRatingIdA)]),
      'swap rating delete',
    );
    await expectDenied(
      await commit(studentC.token, [
        updateWrite(
          'sessionRatings',
          `${swapSessionId}_${studentC.uid}`,
          validSwapRating({ reviewerUid: studentC.uid }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'non-participant swap rating',
    );
    await expectDenied(
      await commit(studentB.token, [
        updateWrite(
          'sessionRatings',
          `${swapSessionId}_${studentB.uid}`,
          validSwapRating({
            reviewerUid: studentB.uid,
            revieweeUid: studentB.uid,
          }),
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'self swap rating',
    );

    // A pending swap request must not be ratable.
    const pendingReqId = `pending-swap-${crypto.randomUUID().slice(0, 8)}`;
    const seedPending = await commit('owner', [
      updateWrite('swapRequests', pendingReqId, {
        senderUid: studentA.uid,
        receiverUid: studentC.uid,
        offeredSkill: 'Dart',
        requestedSkill: 'Python',
        offeredSkillKey: 'dart',
        requestedSkillKey: 'python',
        status: 'pending',
        createdAt: new Date(),
        updatedAt: new Date(),
      }),
    ]);
    assert.equal(seedPending.status, 200, await seedPending.text());
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'sessionRatings',
          `swap_${pendingReqId}_${studentA.uid}`,
          {
            sessionId: `swap_${pendingReqId}`,
            requestId: pendingReqId,
            reviewerUid: studentA.uid,
            revieweeUid: studentC.uid,
            rating: 4,
          },
          {
            transforms: serverTimestampTransforms('createdAt'),
            precondition: { exists: false },
          },
        ),
      ]),
      'pending swap rating',
    );
  });
  await check('owner can upload, read, and update cover photo while other student cannot write it', async () => {
    const coverPath = `profile_photos/${studentA.uid}/cover`;
    const pngBytes = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13]);
    const upload = await uploadStorageObject(coverPath, studentA.token, pngBytes, 'image/png');
    assert.equal(upload.status, 200, await upload.text());

    const readPeer = await storageRequest(coverPath, { token: studentB.token });
    assert.equal(readPeer.status, 200, await readPeer.text());

    await expectDenied(
      await uploadStorageObject(coverPath, studentB.token, pngBytes, 'image/png'),
      'non-owner cover upload',
    );
    await expectDenied(
      await uploadStorageObject(coverPath, studentA.token, Buffer.from('plain text'), 'text/plain'),
      'non-image cover upload',
    );

    const profileUpdate = await commit(studentA.token, [
      updateWrite('publicProfiles', studentA.uid, { coverPhotoPath: coverPath }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);
    assert.equal(profileUpdate.status, 200, await profileUpdate.text());

    await expectDenied(
      await commit(studentA.token, [
        updateWrite('publicProfiles', studentA.uid, { coverPhotoPath: `profile_photos/${studentB.uid}/cover` }, {
          transforms: serverTimestampTransforms('updatedAt'),
        }),
      ]),
      'other uid coverPhotoPath',
    );
  });
}

async function adminSecurityTests(studentA, studentB, studentC) {
  const adminUser = await createUser();
  // Grant admin role via Emulator Admin ('owner') — clients can never write admins/{uid}.
  const grantAdmin = await commit('owner', [
    updateWrite('admins', adminUser.uid, { role: 'admin' }),
  ]);
  assert.equal(grantAdmin.status, 200, await grantAdmin.text());

  await check('non-admin cannot escalate privileges, suspend users, or write audit logs', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite('admins', studentA.uid, { role: 'admin' }),
      ]),
      'self-admin escalation',
    );
    await expectDenied(
      await commit(adminUser.token, [
        updateWrite('admins', studentB.uid, { role: 'admin' }),
      ]),
      'client admin grant blocked even for admins',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'suspendedUsers',
          studentB.uid,
          { reason: 'Unauthorized ban', suspendedByUid: studentA.uid },
          { transforms: serverTimestampTransforms('createdAt') },
        ),
      ]),
      'non-admin suspend user',
    );
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'auditLogs',
          `fake-log-${crypto.randomUUID().slice(0, 6)}`,
          {
            actorUid: studentA.uid,
            action: 'fake',
            targetId: studentB.uid,
            details: 'Should be denied.',
          },
          { transforms: serverTimestampTransforms('createdAt') },
        ),
      ]),
      'non-admin audit log write',
    );
  });

  const reportId = `report-${crypto.randomUUID().slice(0, 8)}`;
  await check('verified student can submit report; non-reporter cannot read it; admin can resolve it', async () => {
    await expectDenied(
      await commit(studentA.token, [
        updateWrite(
          'reports',
          `self-${reportId}`,
          {
            reporterUid: studentA.uid,
            targetUid: studentA.uid,
            category: 'spam',
            reason: 'Self report blocked',
            status: 'open',
          },
          { transforms: serverTimestampTransforms('createdAt', 'updatedAt') },
        ),
      ]),
      'self-report denied',
    );

    const createReport = await commit(studentA.token, [
      updateWrite(
        'reports',
        reportId,
        {
          reporterUid: studentA.uid,
          targetUid: studentC.uid,
          category: 'spam',
          reason: 'Sending unsolicited links.',
          status: 'open',
        },
        { transforms: serverTimestampTransforms('createdAt', 'updatedAt') },
      ),
    ]);
    assert.equal(createReport.status, 200, await createReport.text());

    await expectDenied(
      await getDocument('reports', reportId, studentB.token),
      'unrelated student reading report',
    );

    const adminRead = await getDocument('reports', reportId, adminUser.token);
    assert.equal(adminRead.status, 200, await adminRead.text());

    const resolve = await commit(adminUser.token, [
      updateWrite(
        'reports',
        reportId,
        {
          status: 'resolved',
          resolutionNote: 'Warned and suspended account.',
          reviewedByUid: adminUser.uid,
        },
        { transforms: serverTimestampTransforms('updatedAt') },
      ),
    ]);
    assert.equal(resolve.status, 200, await resolve.text());

    await expectDenied(
      await commit(adminUser.token, [deleteWrite('reports', reportId)]),
      'reports cannot be deleted',
    );
  });

  await check('admin suspension blocks target writes server-side and audit logs are immutable', async () => {
    const auditId = `audit-${crypto.randomUUID().slice(0, 8)}`;
    const suspendBatch = await commit(adminUser.token, [
      updateWrite(
        'suspendedUsers',
        studentC.uid,
        {
          reason: 'Confirmed spam abuse.',
          suspendedByUid: adminUser.uid,
        },
        { transforms: serverTimestampTransforms('createdAt') },
      ),
      updateWrite(
        'auditLogs',
        auditId,
        {
          actorUid: adminUser.uid,
          action: 'suspend_user',
          targetId: studentC.uid,
          details: 'Confirmed spam abuse.',
        },
        { transforms: serverTimestampTransforms('createdAt') },
      ),
    ]);
    assert.equal(suspendBatch.status, 200, await suspendBatch.text());

    // Suspended user can read their own suspension notice but is denied writes.
    const selfReadSuspension = await getDocument(
      'suspendedUsers',
      studentC.uid,
      studentC.token,
    );
    assert.equal(selfReadSuspension.status, 200, await selfReadSuspension.text());

    await expectDenied(
      await commit(studentC.token, [
        updateWrite(
          'reports',
          `spam-${crypto.randomUUID().slice(0, 6)}`,
          {
            reporterUid: studentC.uid,
            targetUid: studentA.uid,
            category: 'other',
            reason: 'Retaliatory spam report.',
            status: 'open',
          },
          { transforms: serverTimestampTransforms('createdAt', 'updatedAt') },
        ),
      ]),
      'suspended user cannot create reports',
    );

    // Audit log is immutable even for admins.
    await expectDenied(
      await commit(adminUser.token, [
        updateWrite('auditLogs', auditId, { details: 'Tampered' }),
      ]),
      'audit log update denied',
    );
    await expectDenied(
      await commit(adminUser.token, [deleteWrite('auditLogs', auditId)]),
      'audit log delete denied',
    );

    // Reinstate studentC so subsequent tests remain clean.
    const reinstate = await commit(adminUser.token, [
      deleteWrite('suspendedUsers', studentC.uid),
    ]);
    assert.equal(reinstate.status, 200, await reinstate.text());
  });
}

async function callAndAttachmentTests(studentA, studentB, studentC, requestId) {
  const ok = async (response) =>
    assert.equal(response.status, 200, await response.text());
  const createCall = (user, id, fields = {}) =>
    commit(user.token, [
      updateWrite('calls', id, {
        requestId,
        callerUid: studentA.uid,
        calleeUid: studentB.uid,
        video: true,
        status: 'ringing',
        offer: 'v=0 offer',
        answer: '',
        ...fields,
      }, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]);
  const updateCall = (user, id, fields) =>
    commit(user.token, [
      updateWrite('calls', id, fields, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);
  const over = (status) => ({ status, offer: '', answer: '' });

  await check('only chat partners can call each other', async () => {
    await ok(await createCall(studentA, 'call-1'));
    await expectDenied(
      await createCall(studentC, 'call-x', { callerUid: studentC.uid }),
      'outsider calling',
    );
    await expectDenied(await createCall(studentC, 'call-y'), 'spoofed caller');
    await expectDenied(
      await createCall(studentA, 'call-z', { calleeUid: studentC.uid }),
      'calling an outsider',
    );
    await expectDenied(await getDocument('calls', 'call-1', studentC.token), 'outsider reading');
    await ok(await getDocument('calls', 'call-1', studentB.token));
  });

  await check('call candidates are limited to the two callers', async () => {
    const addCandidate = (user, id, fromUid = user.uid) =>
      commit(user.token, [
        updateWrite('calls/call-1/candidates', id, {
          fromUid,
          candidate: 'candidate:1',
          sdpMid: '0',
          sdpMLineIndex: 0,
        }),
      ]);
    await ok(await addCandidate(studentA, 'c1'));
    await expectDenied(await addCandidate(studentC, 'c2'), 'outsider candidate');
    await expectDenied(await addCandidate(studentB, 'c3', studentA.uid), 'spoofed candidate');
    await expectDenied(
      await getDocument('calls/call-1/candidates', 'c1', studentC.token),
      'outsider reading a candidate',
    );
    await expectDenied(
      await commit(studentB.token, [deleteWrite('calls/call-1/candidates', 'c1')]),
      'deleting the other candidate',
    );
    await ok(await commit(studentA.token, [deleteWrite('calls/call-1/candidates', 'c1')]));
  });

  await check('calls follow their allowed steps and erase connection details', async () => {
    await expectDenied(
      await updateCall(studentA, 'call-1', { status: 'active', answer: 'v=0' }),
      'caller answering',
    );
    await ok(await updateCall(studentB, 'call-1', { status: 'active', answer: 'v=0' }));
    await expectDenied(
      await updateCall(studentB, 'call-1', { status: 'ended' }),
      'ending without erasing details',
    );
    await expectDenied(await updateCall(studentC, 'call-1', over('ended')), 'outsider ending');
    await ok(await updateCall(studentA, 'call-1', over('ended')));
    await expectDenied(
      await updateCall(studentB, 'call-1', { status: 'active', answer: 'v=0' }),
      'reopening a call',
    );
    await ok(await createCall(studentA, 'call-2'));
    await expectDenied(
      await updateCall(studentB, 'call-2', over('missed')),
      'callee marking missed while it still rings',
    );
    await expectDenied(
      await updateCall(studentA, 'call-2', { reached: true }),
      'caller marking their own call as reached',
    );
    await expectDenied(
      await updateCall(studentB, 'call-2', { reached: true, status: 'active', answer: 'v=0' }),
      'reached combined with answering',
    );
    await ok(await updateCall(studentB, 'call-2', { reached: true }));
    await ok(await updateCall(studentB, 'call-2', over('declined')));
    await expectDenied(
      await updateCall(studentB, 'call-2', { reached: true }),
      'marking a finished call as reached',
    );
  });

  await check('notification tokens are private to their owner', async () => {
    const save = (token) =>
      commit(token, [
        updateWrite(`users/${studentA.uid}/devices`, 'token-1', { platform: 'android' }, {
          transforms: serverTimestampTransforms('updatedAt'),
        }),
      ]);
    await expectDenied(await save(studentB.token), 'saving a token for someone else');
    await ok(await save(studentA.token));
    await expectDenied(
      await getDocument(`users/${studentA.uid}/devices`, 'token-1', studentB.token),
      'reading another token',
    );
  });

  const mediaPath = (user, id) => `chat_media/${requestId}/${user.uid}/${id}`;
  const upload = (user, path, contentType) =>
    fetch(`${storageBase}/b/${storageBucket}/o?name=${encodeURIComponent(path)}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${user.token}`, 'Content-Type': contentType },
      body: Buffer.from('attachment bytes'),
    });
  const docx =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

  await check('chat files can be sent and opened only by the two students', async () => {
    await ok(await upload(studentA, mediaPath(studentA, 'file-1'), docx));
    await ok(await upload(studentA, mediaPath(studentA, 'photo-1'), 'image/png'));
    await ok(await upload(studentB, mediaPath(studentB, 'voice-1'), 'audio/mp4'));
    await ok(await upload(studentA, mediaPath(studentA, 'video-1'), 'video/mp4'));
    await expectDenied(
      await upload(studentC, mediaPath(studentC, 'file-2'), docx),
      'outsider upload',
    );
    await expectDenied(
      await upload(studentB, mediaPath(studentA, 'file-3'), docx),
      'upload as the other student',
    );
    const read = (user) =>
      fetch(
        `${storageBase}/b/${storageBucket}/o/${encodeURIComponent(mediaPath(studentA, 'file-1'))}?alt=media`,
        { headers: { Authorization: `Bearer ${user.token}` } },
      );
    await ok(await read(studentB));
    await expectDenied(await read(studentC), 'outsider download');
  });

  await check('chat files reject programs, web pages, and replacement', async () => {
    for (const type of ['text/html', 'image/svg+xml', 'application/x-msdownload']) {
      await expectDenied(await upload(studentA, mediaPath(studentA, 'bad'), type), type);
    }
    await expectDenied(
      await upload(studentA, mediaPath(studentA, 'file-1'), docx),
      'replacing a sent file',
    );
  });

  await check('attachment messages must link to the sender\'s own file', async () => {
    const send = (id, attachment, text = '') =>
      commit(studentA.token, [
        updateWrite(`conversations/${requestId}/messages`, id, {
          senderUid: studentA.uid,
          text,
          ...(attachment ? { attachment } : {}),
        }, {
          transforms: serverTimestampTransforms('createdAt'),
          precondition: { exists: false },
        }),
      ]);
    const attachment = (id) => ({
      kind: 'file',
      path: mediaPath(studentA, id),
      name: 'Notes.docx',
      contentType: docx,
      size: 16,
    });
    await ok(await send('file-1', attachment('file-1')));
    const video = {
      ...attachment('video-1'), kind: 'video', name: 'clip.mp4', contentType: 'video/mp4',
      size: 90 * 1024 * 1024, durationMs: 8000,
    };
    await ok(await send('video-1', video));
    await expectDenied(
      await send('video-2', { ...video, path: mediaPath(studentA, 'video-2'), size: 101 * 1024 * 1024 }),
      'oversized video',
    );
    await expectDenied(
      await send('file-8', { ...attachment('file-8'), size: 21 * 1024 * 1024 }),
      'oversized document',
    );
    await expectDenied(await send('empty', null), 'empty message');
    await expectDenied(await send('other', attachment('file-1')), 'path of another message');
    await expectDenied(
      await send('file-9', { ...attachment('file-9'), kind: 'program' }),
      'unknown kind',
    );
  });
}

async function blockingAndDeletionTests() {
  const alice = await createUser();
  const bob = await createUser();
  for (const [user, teach, learn] of [
    [alice, 'Dart', 'Design'],
    [bob, 'Design', 'Dart'],
  ]) {
    const created = await createProfile(
      user,
      profileFields({
        teachSkills: [teach],
        learnSkills: [learn],
        teachSkillKeys: [teach.toLowerCase()],
        learnSkillKeys: [learn.toLowerCase()],
      }),
    );
    assert.equal(created.status, 200, await created.text());
  }

  const blockPath = (user) => `users/${user.uid}/blockedUsers`;
  const block = (user, target, token = user.token) =>
    commit(token, [
      updateWrite(blockPath(user), target.uid, {}, {
        transforms: serverTimestampTransforms('createdAt'),
        precondition: { exists: false },
      }),
    ]);
  const unblock = (user, target, token = user.token) =>
    commit(token, [deleteWrite(blockPath(user), target.uid)]);
  const sendRequest = (id) =>
    commit(alice.token, [
      updateWrite('swapRequests', id, {
        senderUid: alice.uid,
        receiverUid: bob.uid,
        offeredSkill: 'Dart',
        requestedSkill: 'Design',
        offeredSkillKey: 'dart',
        requestedSkillKey: 'design',
        status: 'pending',
      }, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]);
  const answer = (id, status) =>
    commit(bob.token, [
      updateWrite('swapRequests', id, { status }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);
  const sendMessage = (user, requestId) =>
    commit(user.token, [
      updateWrite(`conversations/${requestId}/messages`, crypto.randomUUID(), {
        senderUid: user.uid,
        text: 'Hello',
      }, {
        transforms: serverTimestampTransforms('createdAt'),
        precondition: { exists: false },
      }),
    ]);
  const proposeSession = (user, requestId, id) =>
    commit(user.token, [
      updateWrite('scheduledSessions', id, {
        requestId,
        participantUids: [alice.uid, bob.uid],
        proposedByUid: user.uid,
        startsAt: new Date(Date.now() + 86_400_000),
        durationMinutes: 60,
        status: 'pending',
      }, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]);
  const expectOk = async (response) =>
    assert.equal(response.status, 200, await response.text());

  await check('block lists are private, owner-written, and cannot target oneself', async () => {
    await expectDenied(await block(bob, alice, alice.token), 'writing another block list');
    await expectDenied(await block(bob, bob), 'blocking oneself');
    await expectOk(await block(bob, alice));
    await expectDenied(
      await getDocument(blockPath(bob), alice.uid, alice.token),
      'blocked student reading the block',
    );
    await expectDenied(await unblock(bob, alice, alice.token), 'removing a block on oneself');
  });

  await check('a block stops new requests until it is removed', async () => {
    await expectDenied(await sendRequest('blocked-request'), 'request while blocked');
    await expectOk(await unblock(bob, alice));
    await expectOk(await sendRequest('block-flow'));
  });

  await check('a block in either direction stops accepting but not declining', async () => {
    await expectOk(await block(alice, bob));
    await expectDenied(await answer('block-flow', 'accepted'), 'accept while blocked');
    await expectOk(await answer('block-flow', 'rejected'));
    await expectOk(await unblock(alice, bob));
  });

  await check('a block stops messages and sessions for both students', async () => {
    await expectOk(await sendRequest('chat-flow'));
    await expectOk(await answer('chat-flow', 'accepted'));
    await expectOk(
      await commit(alice.token, [
        updateWrite('conversations', 'chat-flow', {
          requestId: 'chat-flow',
          participantUids: [alice.uid, bob.uid],
        }, {
          transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
          precondition: { exists: false },
        }),
      ]),
    );
    await expectOk(await sendMessage(alice, 'chat-flow'));
    await expectOk(await proposeSession(alice, 'chat-flow', 'session-before-block'));
    await expectOk(await block(bob, alice));
    for (const user of [alice, bob]) {
      await expectDenied(await sendMessage(user, 'chat-flow'), 'message while blocked');
      await expectDenied(
        await proposeSession(user, 'chat-flow', `blocked-${user.uid}`),
        'session while blocked',
      );
    }
    const respond = (status) =>
      commit(bob.token, [
        updateWrite('scheduledSessions', 'session-before-block', { status }, {
          transforms: serverTimestampTransforms('updatedAt'),
        }),
      ]);
    await expectDenied(await respond('accepted'), 'accept session while blocked');
    await expectOk(await respond('declined'));
    await expectOk(await unblock(bob, alice));
  });

  await check('only the sender can withdraw a request, and only while pending', async () => {
    await expectOk(await sendRequest('withdraw-flow'));
    await expectDenied(
      await commit(bob.token, [deleteWrite('swapRequests', 'withdraw-flow')]),
      'receiver deleting a request',
    );
    await expectOk(await commit(alice.token, [deleteWrite('swapRequests', 'withdraw-flow')]));
    await expectDenied(
      await commit(alice.token, [deleteWrite('swapRequests', 'chat-flow')]),
      'withdrawing an accepted request',
    );
  });

  await check('students can erase their own profile and private record only', async () => {
    await expectOk(
      await commit(alice.token, [
        updateWrite('users', alice.uid, { email: alice.email }),
      ]),
    );
    const erase = [
      deleteWrite('publicProfiles', alice.uid),
      deleteWrite('users', alice.uid),
    ];
    await expectDenied(await commit(bob.token, erase), 'erasing another account');
    await expectOk(await commit(alice.token, erase));
    assert.equal((await getDocument('publicProfiles', alice.uid, bob.token)).status, 404);
  });
}

async function requestPairAndUnreadTests() {
  const ok = async (response) =>
    assert.equal(response.status, 200, await response.text());
  const [alice, bob, carol] = [await createUser(), await createUser(), await createUser()];
  const skills = { [alice.uid]: ['Dart', 'Design'], [bob.uid]: ['Design', 'Dart'] };
  for (const user of [alice, bob]) {
    const [teach, learn] = skills[user.uid];
    await ok(await createProfile(user, profileFields({
      teachSkills: [teach], learnSkills: [learn],
      teachSkillKeys: [teach.toLowerCase()], learnSkillKeys: [learn.toLowerCase()],
    })));
  }
  const requestWrite = (from, to, id) => {
    const [offered, requested] = skills[from.uid];
    return updateWrite('swapRequests', id, {
      senderUid: from.uid, receiverUid: to.uid,
      offeredSkill: offered, requestedSkill: requested,
      offeredSkillKey: offered.toLowerCase(), requestedSkillKey: requested.toLowerCase(),
      status: 'pending',
    }, {
      transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
      precondition: { exists: false },
    });
  };
  const send = (from, to, id) =>
    rawCommit(from.token, [requestWrite(from, to, id), pairWrite(from.uid, to.uid, id)]);
  const answer = (user, id, status) =>
    rawCommit(user.token, [
      updateWrite('swapRequests', id, { status }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
    ]);

  await check('a request must claim the pair record', async () => {
    await expectDenied(
      await rawCommit(alice.token, [requestWrite(alice, bob, 'pair-0')]),
      'request without a claim',
    );
    await expectDenied(
      await rawCommit(alice.token, [pairWrite(alice.uid, bob.uid, 'pair-0')]),
      'claim without a request',
    );
  });

  await check('simultaneous taps and opposite directions create one request', async () => {
    const responses = await Promise.all([
      send(alice, bob, 'pair-1'), send(alice, bob, 'pair-2'), send(bob, alice, 'pair-3'),
    ]);
    const accepted = responses.filter((response) => response.status === 200);
    assert.equal(accepted.length, 1, responses.map((r) => r.status).join());
    await expectDenied(await send(alice, bob, 'pair-4'), 'second request');
    await expectDenied(await send(bob, alice, 'pair-5'), 'opposite request');
  });

  const openId = async () => {
    const response = await getDocument('requestPairs', pairIdOf(alice.uid, bob.uid), alice.token);
    return (await response.json()).fields.requestId.stringValue;
  };

  await check('a new request is allowed after declining or cancelling', async () => {
    const first = await openId();
    const sender = first === 'pair-3' ? bob : alice;
    const receiver = sender === bob ? alice : bob;
    await ok(await answer(receiver, first, 'rejected'));
    await ok(await send(bob, alice, 'pair-6'));
    await ok(await rawCommit(bob.token, [deleteWrite('swapRequests', 'pair-6')]));
    await ok(await send(alice, bob, 'pair-7'));
  });

  await check('pair records are private and cannot be deleted', async () => {
    const id = pairIdOf(alice.uid, bob.uid);
    await expectDenied(await getDocument('requestPairs', id, carol.token), 'outsider reading');
    await expectDenied(
      await rawCommit(alice.token, [deleteWrite('requestPairs', id)]),
      'deleting a claim',
    );
  });

  const seen = (user, online) =>
    rawCommit(user.token, [
      updateWrite('presence', user.uid, { online }, {
        transforms: serverTimestampTransforms('lastSeen'),
      }),
    ]);

  await check('last seen is visible only to connected students', async () => {
    await ok(await seen(bob, true));
    await expectDenied(await getDocument('presence', bob.uid, alice.token), 'before connecting');
    await ok(await answer(bob, 'pair-7', 'accepted'));
    await ok(await getDocument('presence', bob.uid, alice.token));
    await expectDenied(await getDocument('presence', bob.uid, carol.token), 'outsider');
    await expectDenied(
      await rawCommit(carol.token, [
        updateWrite('presence', bob.uid, { online: false }, {
          transforms: serverTimestampTransforms('lastSeen'),
        }),
      ]),
      'writing for someone else',
    );
  });

  await check('connected students cannot open another request', async () => {
    await expectDenied(await send(alice, bob, 'pair-8'), 'request while connected');
  });

  const chat = 'pair-7';
  const summary = (fields) =>
    updateWrite('conversations', chat, fields, {
      transforms: serverTimestampTransforms('updatedAt'),
    });
  const messageWrite = (id, fields) =>
    updateWrite(`conversations/${chat}/messages`, id, { text: 'Hello', ...fields }, {
      transforms: serverTimestampTransforms('createdAt'),
      precondition: { exists: false },
    });
  const last = (id, user, text = 'Hello') => ({ id, senderUid: user.uid, text });

  await check('a message updates the preview and one unread count', async () => {
    await ok(await rawCommit(alice.token, [
      updateWrite('conversations', chat, {
        requestId: chat, participantUids: [alice.uid, bob.uid],
      }, {
        transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
        precondition: { exists: false },
      }),
    ]));
    await ok(await rawCommit(alice.token, [
      messageWrite('m1', { senderUid: alice.uid }),
      summary({ lastMessage: last('m1', alice), unread: { [bob.uid]: 1 } }),
    ]));
    await expectDenied(
      await rawCommit(alice.token, [
        summary({ lastMessage: last('m1', alice, 'Changed'), unread: { [bob.uid]: 2 } }),
      ]),
      'changing the preview without a message',
    );
    await expectDenied(
      await rawCommit(alice.token, [
        messageWrite('m2', { senderUid: alice.uid }),
        summary({ lastMessage: last('m2', alice), unread: { [bob.uid]: 50 } }),
      ]),
      'inflating the unread count',
    );
    await ok(await rawCommit(alice.token, [
      messageWrite('m2', {
        senderUid: alice.uid,
        replyTo: { id: 'm1', senderUid: alice.uid, text: 'Hello' },
      }),
      summary({ lastMessage: last('m2', alice), unread: { [bob.uid]: 2 } }),
    ]));
  });

  const read = (user, target, unread) =>
    rawCommit(user.token, [
      updateWrite('conversations', chat, { unread }, {
        transforms: serverTimestampTransforms(`readAt.\`${target.uid}\``),
      }),
    ]);

  await check('opening a chat clears only your own count', async () => {
    await expectDenied(await read(alice, bob, { [bob.uid]: 0 }), 'clearing for someone else');
    await expectDenied(await read(carol, carol, { [carol.uid]: 0 }), 'outsider');
    await ok(await read(bob, bob, { [bob.uid]: 0 }));
    await ok(await read(alice, alice, { [bob.uid]: 0, [alice.uid]: 0 }));
  });

  const callWrite = (id) =>
    updateWrite('calls', id, {
      requestId: chat, callerUid: alice.uid, calleeUid: bob.uid, video: false,
      status: 'ringing', offer: 'v=0', answer: '',
    }, {
      transforms: serverTimestampTransforms('createdAt', 'updatedAt'),
      precondition: { exists: false },
    });
  const endCall = (user, id, status, fields = {}) =>
    rawCommit(user.token, [
      updateWrite('calls', id, { status, offer: '', answer: '' }, {
        transforms: serverTimestampTransforms('updatedAt'),
      }),
      messageWrite(`call_${id}`, {
        senderUid: alice.uid, text: '',
        call: { id, video: false, status, seconds: 0 },
        ...fields,
      }),
    ]);

  await check('a finished call leaves one honest chat entry', async () => {
    await ok(await rawCommit(alice.token, [callWrite('call-a')]));
    await expectDenied(
      await rawCommit(alice.token, [
        messageWrite('call_call-a', {
          senderUid: alice.uid, text: '',
          call: { id: 'call-a', video: false, status: 'missed', seconds: 0 },
        }),
      ]),
      'entry while the call still rings',
    );
    await expectDenied(
      await endCall(bob, 'call-a', 'declined', { senderUid: bob.uid }),
      'wrong caller',
    );
    await ok(await endCall(bob, 'call-a', 'declined'));
    await ok(await rawCommit(alice.token, [callWrite('call-b')]));
    await ok(await endCall(alice, 'call-b', 'missed'));
    await expectDenied(await endCall(alice, 'call-b', 'missed'), 'a second entry');
  });
}

const studentA = await createUser();
const studentB = await createUser();
const studentC = await createUser();
await firestoreTests(studentA, studentB, studentC);
const acceptedRequestId = await swapRequestTests(studentA, studentB, studentC);
await chatTests(studentA, studentB, studentC, acceptedRequestId);
await scheduledSessionTests(studentA, studentB, studentC, acceptedRequestId);
await sessionRatingTests(studentA, studentB, studentC, acceptedRequestId);
await storageTests(studentA, studentB);
await adminSecurityTests(studentA, studentB, studentC);
await callAndAttachmentTests(studentA, studentB, studentC, acceptedRequestId);
await blockingAndDeletionTests();
await requestPairAndUnreadTests();
await unverifiedAccessTests(studentA, studentB, acceptedRequestId);
console.log(`Passed ${passed} Firebase Emulator checks.`);
