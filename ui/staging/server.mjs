import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createHash, randomBytes } from 'node:crypto';

const port = Number(process.env.ETUTOR_UI_PORT ?? 18081);
const origin = 'http://127.0.0.1:' + port;
const issuer = new URL(process.env.ETUTOR_STAGING_JWT_ISSUER ??
  'https://localhost:8443/realms/etutor-staging');
const api = 'http://127.0.0.1:' + Number(process.env.ETUTOR_STAGING_API_PORT ?? 18080);
const client = process.env.ETUTOR_UI_OIDC_CLIENT ?? 'etutor-staging-web';
const redirectUri = origin + '/auth/callback';
const accessPath = '/v1/institution/staff-access';
const invites = '/v1/institution/admin-invitations';
const oidc = issuer.href.replace(/\/$/, '') + '/protocol/openid-connect';
const sessions = new Map();
const workspaces = [
  ['admissions', 'Admissions administrator', 'admission.application.create'],
  ['cashier', 'Cashier', 'finance.offline_collection.record'],
  ['approver', 'Approver', 'finance.offline_collection.approve'],
  ['teacher', 'Teacher', 'academic.teacher.work']
];
const id = '[0-9a-fA-F-]{36}';
const admissions = '/v1/admissions/applications';
const cash = '/v1/finance/offline-collections';
const queue = cash + '/allocation-requests';
const routes = {
  'admissions': new RegExp('^/v1/academic/homework(?:/change)?$|^/v1/academic/calendar(?:/entry)?$|^/v1/academic/exams(?:/change)?$|^/v1/academic/timetable(?:/change)?$|^/v1/attendance/(?:register|marks)$|^/v1/students/(?:search|profile|profile/update)$|^' + admissions +
    '(?:/' + id + '/(?:submission|review|approval|seat-reservation|enrollment|fee-initialization))?$'),
  'cashier': new RegExp('^/v1/finance/relief$|^' + cash + '(?:/' + id + '/allocation-requests)?$'),
  'teacher': /^\/v1\/(?:academic\/(?:teacher-workspace|homework(?:\/change)?|exams(?:\/change)?)|attendance\/(?:register|marks))$/,
  'approver': new RegExp('^/v1/finance/relief/decision$|^(?:' + cash + '/' + id + '/approval|' + queue + '/' + id + '/approval)$')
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
  res.setHeader('Set-Cookie', 'etutor_ui=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0');
}

function redirect(res, location) {
  res.writeHead(303, { Location: location });
  res.end();
}

async function exchangeCode(code, verifier) {
  const response = await fetch(oidc + '/token', {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
    body: new URLSearchParams({
      client_id: client, grant_type: 'authorization_code', code,
      redirect_uri: redirectUri, code_verifier: verifier
    })
  });
  return response.ok ? response.json() : null;
}

async function readAccess(token) {
  const response = await fetch(api + accessPath, {
    headers: { Authorization: 'Bearer ' + token }, redirect: 'error', signal: AbortSignal.timeout(8000)
  });
  if (response.status === 401 || response.status === 403) return null;
  if (!response.ok) throw new Error('Staff access service unavailable');
  const access = await response.json();
  const roles = workspaces.filter(([, , permission]) => access.permissions.includes(permission))
    .map(([id, label]) => ({ id, label }));
  return { ...access, roles };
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
      if (!session?.token) return respond(res, 200, { user: null });
      const user = await readAccess(session.token);
      if (user?.roles.length) return respond(res, 200, { user });
      sessions.delete(sessionId);
      expireSession(res);
      return respond(res, 200, { user: null, detail: 'This account has no active eTutor workspace.' });
    }
    if (req.method === 'POST' && path === '/sign-out') {
      sessions.delete(sessionId);
      expireSession(res);
      return respond(res, 200, {});
    }
    if (req.method === 'POST' && path === '/auth/start') {
      sessions.delete(sessionId);
      expireSession(res);
      if (sessions.size >= 32) return respond(res, 429, { detail: 'Try again shortly.' });
      const key = randomBytes(32).toString('hex');
      const state = randomBytes(32).toString('base64url');
      const verifier = randomBytes(32).toString('base64url');
      sessions.set(key, { state, verifier, expires: now + 300000 });
      res.setHeader('Set-Cookie', 'etutor_ui=' + key + '; HttpOnly; SameSite=Lax; Path=/; Max-Age=300');
      const location = new URL(oidc + '/auth');
      location.search = new URLSearchParams({
        client_id: client, redirect_uri: redirectUri, response_type: 'code', scope: 'openid profile',
        state, code_challenge: createHash('sha256').update(verifier).digest('base64url'),
        code_challenge_method: 'S256', prompt: 'login'
      });
      return respond(res, 200, { location: location.href });
    }
    if (req.method === 'GET' && path === '/auth/callback') {
      if (!session?.state || url.searchParams.get('state') !== session.state) {
        return redirect(res, '/?sign-in=retry');
      }
      sessions.delete(sessionId);
      expireSession(res);
      const code = url.searchParams.get('code');
      if (!code || url.searchParams.has('error') ||
          (url.searchParams.has('iss') && url.searchParams.get('iss') !== issuer.href)) {
        return redirect(res, '/?sign-in=retry');
      }
      try {
        const token = await exchangeCode(code, session.verifier);
        if (!token?.access_token || !Number.isFinite(token.expires_in) || token.expires_in <= 0) {
          return redirect(res, '/?sign-in=retry');
        }
        const access = await readAccess(token.access_token);
        if (!access?.roles.length) return redirect(res, '/?sign-in=denied');
        const key = randomBytes(32).toString('hex');
        sessions.set(key, { token: token.access_token, expires: Date.now() + token.expires_in * 1000 });
        res.setHeader('Set-Cookie', 'etutor_ui=' + key + '; HttpOnly; SameSite=Lax; Path=/');
        return redirect(res, '/');
      } catch {
        return redirect(res, '/?sign-in=unavailable');
      }
    }
    if (!path.startsWith('/v1/')) return respond(res, 404, { detail: 'Page unavailable.' });
    if (!session?.token) return respond(res, 401, { detail: 'Sign in to continue.' });
    const user = await readAccess(session.token);
    if (!user?.roles.length) {
      sessions.delete(sessionId);
      expireSession(res);
      return respond(res, 401, { detail: 'Sign in to continue.' });
    }
    const roleIds = user.roles.map(role => role.id);
    const canReadFinance = req.method === 'GET' && (path === queue || path === '/v1/finance/fee-statement') &&
      roleIds.includes('approver');
    const canManageBranch = path === accessPath + '/branch' && user.permissions.includes('iam.branch.manage');
    const canInvite = path === invites && user.permissions.includes('iam.admin.invite');
    const canPost = req.method === 'POST' && (canInvite || canManageBranch ||
      (path === '/v1/notifications' && roleIds.some(role => role !== 'teacher')) ||
      roleIds.some(role => routes[role].test(path)));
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
