// Edge Function gq-push: sends the push messages of the 1-minute duels through Firebase Cloud
// Messaging (FCM HTTP v1). The app calls it after it made a friend challenge or submitted a duel
// score: { duel: <id> }. The function checks the caller's login, lets gridquake.push_claim decide
// which message is due (each one is sent only once) and sends it to the other player's phones,
// in that player's language. Deployed with JWT check: only signed-in players can call it.
// Secret: FCM_SERVICE_ACCOUNT = the JSON of the Firebase service account (set in Supabase,
// never in the repository).
import { message } from './texts.js';

const SB_URL = Deno.env.get('SUPABASE_URL');
const SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

async function rpc(name, args) {
  const r = await fetch(`${SB_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, 'Content-Type': 'application/json', 'Content-Profile': 'gridquake' },
    body: JSON.stringify(args),
  });
  if (!r.ok) throw new Error(`${name}: ${r.status}`);
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

async function caller(req) {
  const auth = req.headers.get('Authorization') || '';
  const r = await fetch(`${SB_URL}/auth/v1/user`, { headers: { apikey: SERVICE, Authorization: auth } });
  if (!r.ok) return null;
  return (await r.json()).id || null;
}

// An OAuth token for FCM from the service account (a signed JWT), kept for 50 minutes.
let cached = null;
const b64u = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const b64uText = (s) => b64u(new TextEncoder().encode(s));
async function fcmAccess(sa) {
  if (cached && cached.until > Date.now()) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const head = b64uText(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const body = b64uText(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = b64u(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${head}.${body}`)));
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${body}.${sig}` }),
  });
  if (!r.ok) throw new Error(`oauth: ${r.status}`);
  const j = await r.json();
  cached = { token: j.access_token, until: Date.now() + 50 * 60 * 1000 };
  return cached.token;
}

async function send(sa, token, m) {
  const { title, body } = message(m);
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await fcmAccess(sa)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: { token, notification: { title, body },
      data: { duel: String(m.duel), kind: m.kind }, android: { priority: 'high', notification: { tag: `duel-${m.duel}` } } } }),
  });
  if (r.ok) return 'sent';
  const err = await r.text();
  // the app was removed or the token was replaced: forget it
  if (r.status === 404 || err.includes('UNREGISTERED')) { await rpc('push_forget', { p_token: token }); return 'gone'; }
  return `error ${r.status}`;
}

// The app calls from its web view (another origin), so the browser asks first (CORS).
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info' };
const reply = (body, status = 200, type = 'text/plain') => new Response(body, { status, headers: { ...CORS, 'Content-Type': type } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (req.method !== 'POST') return reply('method', 405);
  const uid = await caller(req);
  if (!uid) return reply('login', 401);
  let duel = null;
  try { duel = (await req.json()).duel; } catch (_) { /* no body */ }
  if (typeof duel !== 'string' || !/^[0-9a-f-]{36}$/.test(duel)) return reply('duel', 400);
  const raw = Deno.env.get('FCM_SERVICE_ACCOUNT');
  if (!raw) return reply('no fcm key', 503);
  const sa = JSON.parse(raw);
  const msgs = (await rpc('push_claim', { p_duel: duel, p_caller: uid })) || [];
  const out = [];
  for (const m of msgs) for (const t of m.tokens || []) out.push(await send(sa, t, m));
  return reply(JSON.stringify({ messages: msgs.length, results: out }), 200, 'application/json');
});
