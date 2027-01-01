const UPSTREAM = 'https://opencode.ai/inference/go/openai/v1/chat/completions';
const MAX_BODY_CHARS = 1_500_000;
const SESSION_PATTERN = /^[A-Za-z0-9._-]{1,128}$/;

function json(status, payload, extraHeaders = {}) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...extraHeaders,
    },
  });
}

export default async function handler(request) {
  if (request.method !== 'POST') {
    return json(405, { error: { message: 'Use POST to reach the OpenCode Go proxy.' } }, { Allow: 'POST' });
  }
  const authorization = request.headers.get('authorization') || '';
  if (!authorization.startsWith('Bearer ') || authorization.slice(7).trim().length < 8) {
    return json(401, { error: { message: 'OpenCode Go API key is missing. Add it in Refract Settings.' } });
  }

  let body;
  try {
    const raw = await request.text();
    if (raw.length === 0) return json(400, { error: { message: 'Request body is empty.' } });
    if (raw.length > MAX_BODY_CHARS) return json(413, { error: { message: 'Request body is too large for the OpenCode Go proxy.' } });
    body = JSON.parse(raw);
  } catch {
    return json(400, { error: { message: 'Request body must be JSON.' } });
  }

  if (
    !body ||
    typeof body !== 'object' ||
    typeof body.model !== 'string' ||
    body.model.trim().length === 0 ||
    !Array.isArray(body.messages) ||
    body.messages.length === 0
  ) {
    return json(400, { error: { message: 'A model and at least one message are required.' } });
  }

  const suppliedSession = request.headers.get('x-opencode-session') || '';
  const session = SESSION_PATTERN.test(suppliedSession)
    ? suppliedSession
    : `ses_${crypto.randomUUID().replaceAll('-', '')}`;

  const payload = { model: body.model.trim(), messages: body.messages };
  if (typeof body.temperature === 'number') payload.temperature = body.temperature;

  let upstream;
  try {
    upstream = await fetch(UPSTREAM, {
      method: 'POST',
      headers: {
        Authorization: authorization,
        'Content-Type': 'application/json',
        Accept: 'application/json',
        'x-opencode-session': session,
      },
      body: JSON.stringify(payload),
    });
  } catch {
    return json(502, { error: { message: 'OpenCode Go is unreachable right now. Try again in a moment.' } });
  }

  const text = await upstream.text();
  return new Response(text, {
    status: upstream.status,
    headers: {
      'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}
