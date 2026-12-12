import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';

const port = Number(process.env.ETUTOR_UI_PORT ?? 18081);
const origin = 'http://127.0.0.1:' + port;
const issuer = new URL(process.env.ETUTOR_STAGING_JWT_ISSUER ??
  'https://localhost:8443/realms/etutor-staging');
const api = 'http://127.0.0.1:' + Number(process.env.ETUTOR_STAGING_API_PORT ?? 18080);
const client = 'etutor-staging-cli';
const oidc = issuer.href.replace(/\/$/, '') + '/protocol/openid-connect';
const sessions = new Map();
const accounts = new Map(Object.entries({
  'staging-owner': 'Admissions administrator',
  'staging-cashier': 'Cashier',
  'staging-approver': 'Approver',
  'staging-teacher': 'Teacher'
}));
const id = '[0-9a-fA-F-]{36}';
const admissions = '/v1/admissions/applications';
const cash = '/v1/finance/offline-collections';
const queue = cash + '/allocation-requests';
const routes = {
  'staging-owner': new RegExp('^/v1/academic/homework(?:/change)?$|^/v1/academic/calendar(?:/entry)?$|^/v1/academic/exams(?:/change)?$|^/v1/academic/timetable(?:/change)?$|^/v1/attendance/(?:register|marks)$|^/v1/students/(?:search|profile|profile/update)$|^' + admissions +
    '(?:/' + id + '/(?:submission|review|approval|seat-reservation|enrollment|fee-initialization))?$'),
  'staging-cashier': new RegExp('^/v1/finance/relief$|^' + cash + '(?:/' + id + '/allocation-requests)?$'),
  'staging-teacher': /^\/v1\/(?:academic\/(?:teacher-workspace|homework(?:\/change)?|exams(?:\/change)?)|attendance\/(?:register|marks))$/,
  'staging-approver': new RegExp('^/v1/finance/relief/decision$|^(?:' + cash + '/' + id + '/approval|' + queue + '/' + id + '/approval)$')
};
const assets = new Map(await Promise.all([
  ['/', 'index.html', 'text/html'],
  ['/app.js', 'app.js', 'text/javascript'],
  ['/style.css', 'style.css', 'text/css']
].map(async ([path, filename, type]) =>
  [path, [await readFile(new URL('./public/' + filename, import.meta.url)), type]])));

if (issuer.protocol !== 'https:' || !['localhost', '127.0.0.1'].includes(issuer.hostname) ||
    issuer.username || issuer.password || issuer.search || issuer.hash) {
  throw new Error('Use the local HTTPS staging issuer.');
}

function respond(res, status, body, type = 'application/json') {
  res.writeHead(status, { 'Content-Type': type + '; charset=utf-8' });
  res.end(type === 'application/json' ? JSON.stringify(body) : body);
}

function expireSession(res) {
  res.setHeader('Set-Cookie', 'etutor_ui=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0');
}

async function keycloak(endpoint, fields) {
  const response = await fetch(oidc + endpoint, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
    body: new URLSearchParams({ client_id: client, ...fields })
  });
  return response.json();
}

async function readBody(req, limit = 8192) {
  const chunks = [];
  let bytes = 0;
  for await (const chunk of req) {
    bytes += chunk.length;
    if (bytes > limit) throw new Error('Request too large');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString();
}

const server = createServer(async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Content-Security-Policy',
    "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
  if (req.headers.host !== '127.0.0.1:' + port ||
      (req.method === 'POST' && req.headers.origin !== origin)) {
    return respond(res, 403, { detail: 'Open the UI using its printed local address.' });
  }
  let url;
  try {
    url = new URL(req.url, origin);
  } catch {
    return respond(res, 400, { detail: 'Invalid request address.' });
  }
  const path = url.pathname;
  const sessionId = req.headers.cookie?.match(/(?:^|;\s*)etutor_ui=([a-f0-9]{64})(?:;|$)/)?.[1];
  const now = Date.now();
  for (const [key, value] of sessions) {
    if (value.expires <= now) sessions.delete(key);
  }
  const session = sessions.get(sessionId);
  try {
    if (req.method === 'GET' && assets.has(path)) {
      const [body, type] = assets.get(path);
      return respond(res, 200, body, type);
    }
    if (req.method === 'GET' && path === '/session') {
      return respond(res, 200, { user: session?.user ?? null });
    }
    if (req.method === 'POST' && path === '/sign-out') {
      sessions.delete(sessionId);
      expireSession(res);
      return respond(res, 200, {});
    }
    if (req.method === 'POST' && path === '/device/start') {
      sessions.delete(sessionId);
      expireSession(res);
      if (sessions.size >= 32) return respond(res, 429, { detail: 'Try again shortly.' });
      const grant = await keycloak('/auth/device', { scope: 'openid profile email' });
      if (!grant.device_code) return respond(res, 502, { detail: 'Check the staging CLI client’s device grant settings.' });
      const verification = new URL(grant.verification_uri_complete ?? grant.verification_uri);
      if (verification.origin !== issuer.origin) throw new Error('Unexpected verification URL');
      const key = randomBytes(32).toString('hex');
      sessions.set(key, { code: grant.device_code, expires: Date.now() + grant.expires_in * 1000,
        interval: (grant.interval ?? 5) * 1000, nextPoll: 0 });
      res.setHeader('Set-Cookie', 'etutor_ui=' + key + '; HttpOnly; SameSite=Strict; Path=/');
      return respond(res, 200, { verification: verification.href, code: grant.user_code });
    }
    if (req.method === 'POST' && path === '/device/finish') {
      if (!session?.code) return respond(res, 401, { detail: 'Start a fresh device sign-in.' });
      if (now < session.nextPoll) return respond(res, 429, { detail: 'Wait a few seconds before trying again.' });
      session.nextPoll = now + session.interval;
      if (session.exchanging) return respond(res, 409, { detail: 'Sign-in is already being checked.' });
      session.exchanging = true;
      const grant = await keycloak('/token', {
        grant_type: 'urn:ietf:params:oauth:grant-type:device_code', device_code: session.code
      }).finally(() => { session.exchanging = false; });
      if (sessions.get(sessionId) !== session) {
        return respond(res, 401, { detail: 'Start a fresh device sign-in.' });
      }
      if (grant.error === 'authorization_pending' || grant.error === 'slow_down') {
        if (grant.error === 'slow_down') {
          session.interval += 5000;
          session.nextPoll = Date.now() + session.interval;
        }
        return respond(res, 409, { detail: 'Finish signing in on the Keycloak page, then try again.' });
      }
      sessions.delete(sessionId);
      expireSession(res);
      if (!grant.access_token) return respond(res, 401, { detail: 'Start a fresh device sign-in.' });
      const claims = JSON.parse(Buffer.from(grant.access_token.split('.')[1], 'base64url').toString());
      const role = accounts.get(claims.preferred_username);
      if (!role) return respond(res, 403, { detail: 'Use a configured staging test account.' });
      const key = randomBytes(32).toString('hex');
      const user = { name: claims.preferred_username, role };
      sessions.set(key, { user, token: grant.access_token, expires: Date.now() + grant.expires_in * 1000 });
      res.setHeader('Set-Cookie', 'etutor_ui=' + key + '; HttpOnly; SameSite=Strict; Path=/');
      return respond(res, 200, { user });
    }
    if (!path.startsWith('/v1/')) return respond(res, 404, { detail: 'Page unavailable.' });
    if (!session?.token) return respond(res, 401, { detail: 'Sign in to continue.' });
    const canReadFinance = req.method === 'GET' && (path === queue || path === '/v1/finance/fee-statement') && session.user.name === 'staging-approver';
    const canPost = req.method === 'POST' && ((path === '/v1/notifications' && session.user.name !== 'staging-teacher') || routes[session.user.name].test(path));
    if (!canReadFinance && !canPost) return respond(res, 403, { detail: 'This action is unavailable for your staging role.' });
    const headers = { Authorization: 'Bearer ' + session.token };
    let body;
    if (canPost) {
      const key = req.headers['idempotency-key'];
      if (typeof key !== 'string' || !/^[a-f0-9-]{36}$/.test(key)) {
        return respond(res, 400, { detail: 'A request key is required.' });
      }
      headers['Idempotency-Key'] = key;
      headers['Content-Type'] = 'application/json';
      body = await readBody(req, ['/v1/attendance/marks','/v1/academic/exams/change','/v1/academic/homework/change'].includes(path) ? 131072 : 8192);
    }
    const response = await fetch(api + path + url.search, {
      method: req.method, headers, body, redirect: 'error', signal: AbortSignal.timeout(15000)
    });
    return respond(res, response.status, await response.json());
  } catch {
    return respond(res, 502, { detail: 'The staging service could not be reached or returned an unexpected response. Check the local services and retry.' });
  }
});

server.listen(port, '127.0.0.1', () => console.log('eTutor staging UI at ' + origin));
