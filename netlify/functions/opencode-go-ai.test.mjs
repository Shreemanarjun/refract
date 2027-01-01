import test from 'node:test';
import assert from 'node:assert/strict';

import handler from './opencode-go-ai.mjs';

function postRequest(body, headers = {}) {
  return new Request('https://refract.test/api/ai/opencode-go', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

test('rejects non-POST methods', async () => {
  const response = await handler(new Request('https://refract.test/api/ai/opencode-go'));
  assert.equal(response.status, 405);
  assert.equal(response.headers.get('allow'), 'POST');
});

test('requires a bearer key before calling upstream', async () => {
  const original = globalThis.fetch;
  let called = false;
  globalThis.fetch = async () => {
    called = true;
    throw new Error('should not run');
  };
  try {
    const response = await handler(postRequest({ model: 'glm-5.3', messages: [{ role: 'user', content: 'Hi' }] }));
    assert.equal(response.status, 401);
    const body = await response.json();
    assert.match(body.error.message, /API key/);
    assert.equal(called, false);
  } finally {
    globalThis.fetch = original;
  }
});

test('rejects malformed JSON and incomplete payloads', async () => {
  const headers = { Authorization: 'Bearer oc_test_key_123456' };
  const badJson = await handler(postRequest('{not json', headers));
  assert.equal(badJson.status, 400);

  const noMessages = await handler(postRequest({ model: 'glm-5.3', messages: [] }, headers));
  assert.equal(noMessages.status, 400);

  const noModel = await handler(postRequest({ model: '', messages: [{ role: 'user', content: 'Hi' }] }, headers));
  assert.equal(noModel.status, 400);
});

test('forwards the request to OpenCode Go with a stable session header', async () => {
  const original = globalThis.fetch;
  let seenUrl = '';
  let seenInit = null;
  globalThis.fetch = async (url, init) => {
    seenUrl = url;
    seenInit = init;
    return new Response(JSON.stringify({ choices: [{ message: { content: '{"reply":"ok"}' } }] }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
  try {
    const response = await handler(
      postRequest(
        {
          model: 'glm-5.3',
          messages: [
            { role: 'system', content: 'You are Refract.' },
            { role: 'user', content: 'Proofread my abstract' },
          ],
          session: 'ignored-body-session',
        },
        {
          Authorization: 'Bearer oc_test_key_123456',
          'x-opencode-session': 'ses_thread_abc',
        },
      ),
    );
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.equal(seenUrl, 'https://opencode.ai/inference/go/openai/v1/chat/completions');
    assert.equal(seenInit.method, 'POST');
    assert.equal(seenInit.headers.Authorization, 'Bearer oc_test_key_123456');
    assert.equal(seenInit.headers['x-opencode-session'], 'ses_thread_abc');
    const forwarded = JSON.parse(seenInit.body);
    assert.equal(forwarded.model, 'glm-5.3');
    assert.equal(forwarded.messages.length, 2);
    assert.equal(forwarded.session, undefined);
    const body = await response.json();
    assert.equal(body.choices[0].message.content, '{"reply":"ok"}');
  } finally {
    globalThis.fetch = original;
  }
});

test('generates a session id when the client omits or sends an invalid one', async () => {
  const original = globalThis.fetch;
  let seenInit = null;
  globalThis.fetch = async (_url, init) => {
    seenInit = init;
    return new Response('{}', { status: 200, headers: { 'content-type': 'application/json' } });
  };
  try {
    await handler(
      postRequest(
        { model: 'kimi-k3.1-pro', messages: [{ role: 'user', content: 'Hello' }] },
        { Authorization: 'Bearer oc_test_key_123456', 'x-opencode-session': 'bad session with spaces' },
      ),
    );
    assert.match(seenInit.headers['x-opencode-session'], /^ses_[a-f0-9]{32}$/);
  } finally {
    globalThis.fetch = original;
  }
});

test('passes provider errors through and maps network failures to 502', async () => {
  const original = globalThis.fetch;
  globalThis.fetch = async () =>
    new Response(JSON.stringify({ error: { message: 'Invalid credential' } }), {
      status: 401,
      headers: { 'content-type': 'application/json' },
    });
  try {
    const unauthorized = await handler(
      postRequest(
        { model: 'glm-5.3', messages: [{ role: 'user', content: 'Hi' }] },
        { Authorization: 'Bearer oc_wrong_key_123456' },
      ),
    );
    assert.equal(unauthorized.status, 401);
    assert.match((await unauthorized.json()).error.message, /Invalid credential/);
  } finally {
    globalThis.fetch = original;
  }

  globalThis.fetch = async () => {
    throw new Error('network down');
  };
  try {
    const failed = await handler(
      postRequest(
        { model: 'glm-5.3', messages: [{ role: 'user', content: 'Hi' }] },
        { Authorization: 'Bearer oc_test_key_123456' },
      ),
    );
    assert.equal(failed.status, 502);
    assert.match((await failed.json()).error.message, /unreachable/);
  } finally {
    globalThis.fetch = original;
  }
});
