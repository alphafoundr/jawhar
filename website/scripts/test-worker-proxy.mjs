import test from 'node:test';
import assert from 'node:assert/strict';
import worker, {
  PROXY_ALLOWED_HOSTS,
  isPrivateOrLoopbackHost,
  isAllowedProxyUrl,
  shouldForwardAuthHeaders,
} from '../worker/index.js';

test('PROXY_ALLOWED_HOSTS matches expected allow-list', () => {
  assert.deepEqual(PROXY_ALLOWED_HOSTS, [
    'apis.quran.foundation',
    'prelive-apis.quran.foundation',
    'prelive-oauth2.quran.foundation',
    'oauth2.quran.foundation',
    'quranenc.com',
    'mp3quran.net',
  ]);
});

test('isPrivateOrLoopbackHost blocks private, loopback, link-local, CGNAT, and IPv6 local hosts', () => {
  const blocked = [
    'localhost',
    'api.localhost',
    '0.0.0.0',
    '10.0.0.1',
    '127.0.0.1',
    '172.16.0.1',
    '172.31.255.255',
    '192.168.1.1',
    '169.254.169.254',
    '100.64.0.1',
    '100.127.255.254',
    '[::1]',
    '::1',
    '[::]',
    '[fc00::1]',
    '[fd12::1]',
    '[fe80::1]',
    '[::ffff:7f00:1]',
    '[::ffff:127.0.0.1]',
    '[::ffff:a9fe:a9fe]',
  ];
  for (const host of blocked) {
    assert.equal(isPrivateOrLoopbackHost(host), true, `expected ${host} to be blocked`);
  }

  for (const host of ['apis.quran.foundation', 'quranenc.com', '8.8.8.8', '172.32.0.1']) {
    assert.equal(isPrivateOrLoopbackHost(host), false, `expected ${host} to be allowed`);
  }
});

test('isAllowedProxyUrl allows only HTTPS to allow-listed hosts without credentials', () => {
  const allowed = [
    'https://apis.quran.foundation/content/api/v4/chapters',
    'https://oauth2.quran.foundation/oauth2/token',
    'https://prelive-apis.quran.foundation/v4/verses',
    'https://prelive-oauth2.quran.foundation/oauth2/token',
    'https://quranenc.com/api/v1/translation/sura/english_saheeh/1',
    'https://server8.mp3quran.net/afs/001.mp3',
  ];
  for (const url of allowed) {
    assert.equal(isAllowedProxyUrl(url), true, `expected ${url} to be allowed`);
  }

  const blocked = [
    'http://apis.quran.foundation/v4/chapters',
    'https://user:pass@apis.quran.foundation/v4/chapters',
    'https://example.com/',
    'https://evilquranenc.com/api',
    'https://apis.quran.foundation.evil.com/',
    'https://localhost/secret',
    'https://127.0.0.1/secret',
    'https://169.254.169.254/latest/meta-data/',
    'https://[::1]/secret',
    'https://[::ffff:127.0.0.1]/secret',
    'https://2130706433/',
    'https://0x7f000001/',
    'not-a-url',
  ];
  for (const url of blocked) {
    assert.equal(isAllowedProxyUrl(url), false, `expected ${url} to be blocked`);
  }
});

test('shouldForwardAuthHeaders only returns true for quran.foundation hosts', () => {
  assert.equal(shouldForwardAuthHeaders('https://apis.quran.foundation/v4'), true);
  assert.equal(shouldForwardAuthHeaders('https://oauth2.quran.foundation/token'), true);
  assert.equal(shouldForwardAuthHeaders('https://quran.foundation/'), true);
  assert.equal(shouldForwardAuthHeaders('https://quranenc.com/api'), false);
  assert.equal(shouldForwardAuthHeaders('https://mp3quran.net/afs/001.mp3'), false);
  assert.equal(shouldForwardAuthHeaders('https://evilquran.foundation/'), false);
});

test('worker OPTIONS /api/proxy returns 204 with CORS headers', async () => {
  const req = new Request('https://jawhar.alphafoundr.com/api/proxy', { method: 'OPTIONS' });
  const res = await worker.fetch(req, { ASSETS: { fetch: () => { throw new Error('unexpected ASSETS call'); } } });
  assert.equal(res.status, 204);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), '*');
  assert.equal(res.headers.get('Access-Control-Allow-Methods'), 'GET, POST, OPTIONS');
  assert.equal(
    res.headers.get('Access-Control-Allow-Headers'),
    'Content-Type, Authorization, x-auth-token, x-client-id'
  );
  assert.equal(res.headers.get('Access-Control-Max-Age'), '86400');
});

test('worker /api/proxy returns 400 when url param is missing and 403 for SSRF/disallowed targets', async () => {
  const env = { ASSETS: { fetch: () => { throw new Error('unexpected ASSETS call'); } } };

  const missing = await worker.fetch(new Request('https://jawhar.alphafoundr.com/api/proxy'), env);
  assert.equal(missing.status, 400);

  for (const target of [
    'https://127.0.0.1/admin',
    'https://169.254.169.254/latest/meta-data/',
    'https://[::1]/admin',
    'https://localhost:3050/',
    'https://example.com/',
    'http://apis.quran.foundation/v4',
  ]) {
    const req = new Request(
      `https://jawhar.alphafoundr.com/api/proxy?url=${encodeURIComponent(target)}`
    );
    const res = await worker.fetch(req, env);
    assert.equal(res.status, 403, `expected 403 for ${target}`);
    assert.equal(res.headers.get('Access-Control-Allow-Origin'), '*');
  }

  const badMethod = await worker.fetch(
    new Request('https://jawhar.alphafoundr.com/api/proxy', { method: 'DELETE' }),
    env
  );
  assert.equal(badMethod.status, 405);
});

test('worker /api/proxy forwards auth headers only to quran.foundation and sets CORS', async () => {
  const calls = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (targetUrl, options) => {
    calls.push({ targetUrl, options });
    return new Response(JSON.stringify({ ok: true }), {
      status: 200,
      headers: {
        'Content-Type': 'application/json',
        'Access-Control-Allow-Origin': 'https://upstream.example',
        'Content-Encoding': 'gzip',
        'X-Custom-Header': 'kept',
      },
    });
  };

  try {
    const env = { ASSETS: { fetch: () => { throw new Error('unexpected ASSETS call'); } } };

    // Quran Foundation target: auth headers forwarded
    const qfReq = new Request(
      `https://jawhar.alphafoundr.com/api/proxy?url=${encodeURIComponent('https://apis.quran.foundation/v4/chapters')}`,
      {
        method: 'GET',
        headers: {
          Authorization: 'Bearer secret',
          'x-auth-token': 'tok',
          'x-client-id': 'cid',
          'Content-Type': 'application/json',
        },
      }
    );
    const qfRes = await worker.fetch(qfReq, env);
    assert.equal(qfRes.status, 200);
    assert.equal(qfRes.headers.get('Access-Control-Allow-Origin'), '*');
    assert.equal(qfRes.headers.get('Content-Encoding'), null);
    assert.equal(qfRes.headers.get('X-Custom-Header'), 'kept');
    assert.equal(calls[0].options.headers.get('Authorization'), 'Bearer secret');
    assert.equal(calls[0].options.headers.get('x-auth-token'), 'tok');
    assert.equal(calls[0].options.headers.get('x-client-id'), 'cid');

    // Public content target: auth headers stripped
    const pubReq = new Request(
      `https://jawhar.alphafoundr.com/api/proxy?url=${encodeURIComponent('https://quranenc.com/api/v1/translation')}`,
      {
        method: 'GET',
        headers: {
          Authorization: 'Bearer secret',
          'x-auth-token': 'tok',
          'x-client-id': 'cid',
        },
      }
    );
    const pubRes = await worker.fetch(pubReq, env);
    assert.equal(pubRes.status, 200);
    assert.equal(calls[1].options.headers.get('Authorization'), null);
    assert.equal(calls[1].options.headers.get('x-auth-token'), null);
    assert.equal(calls[1].options.headers.get('x-client-id'), null);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('worker falls through to env.ASSETS.fetch for non-proxy paths', async () => {
  let assetCalledWith = null;
  const env = {
    ASSETS: {
      fetch: async (request) => {
        assetCalledWith = new URL(request.url).pathname;
        return new Response('<html>ok</html>', { status: 200 });
      },
    },
  };

  const res = await worker.fetch(new Request('https://jawhar.alphafoundr.com/download'), env);
  assert.equal(res.status, 200);
  assert.equal(assetCalledWith, '/download');
});
