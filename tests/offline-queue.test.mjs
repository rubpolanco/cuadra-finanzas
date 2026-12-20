import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const { classify, toRequest, createQueue } = createRequire(import.meta.url)('../offline-queue.js');

const memory = () => { const data = {}; return { getItem: k => data[k] ?? null, setItem: (k, v) => { data[k] = String(v); } }; };
const auth = { url: 'https://x.supabase.co', key: 'anon', token: 'jwt', userId: 'u1' };
const op = (id, extra = {}) => ({ id, userId: 'u1', table: 'budgets', method: 'upsert', body: { a: id }, onConflict: 'user_id,month,category', ...extra });
const reply = (status, json = {}) => ({ status, statusText: '', json: async () => json });
const make = (responses, getAuth = async () => auth) => {
  const storage = memory(), calls = [];
  const fetch = async (url, init) => { calls.push({ url, init }); const next = responses.shift(); if (next instanceof Error) throw next; return next; };
  return { storage, calls, q: createQueue({ storage, fetch, getAuth }) };
};

test('classify: 2xx ok, offline/5xx/auth/throttle retry, other 4xx reject', () => {
  assert.equal(classify(201), 'ok');
  for (const s of [0, undefined, 500, 503, 401, 408, 429]) assert.equal(classify(s), 'retry', String(s));
  for (const s of [400, 403, 404, 409, 422]) assert.equal(classify(s), 'reject', String(s));
});

test('toRequest builds PostgREST calls and refuses unfiltered update/delete', () => {
  const up = toRequest(op('1'), auth);
  assert.equal(up.url, 'https://x.supabase.co/rest/v1/budgets?on_conflict=user_id%2Cmonth%2Ccategory');
  assert.equal(up.init.method, 'POST');
  assert.match(up.init.headers.Prefer, /merge-duplicates/);
  assert.equal(up.init.headers.Authorization, 'Bearer jwt');
  const del = toRequest({ id: '2', table: 'savings_goals', method: 'delete', match: { id: 'g 1', user_id: 'u1' } }, auth);
  assert.equal(del.url, 'https://x.supabase.co/rest/v1/savings_goals?id=eq.g%201&user_id=eq.u1');
  assert.equal(del.init.method, 'DELETE');
  assert.throws(() => toRequest({ id: '3', table: 'transactions', method: 'update', body: {} }, auth));
  assert.throws(() => toRequest({ id: '4', table: 'a;drop', method: 'upsert', body: {} }, auth));
});

test('enqueue de-duplicates by op id and survives a reload of the storage', () => {
  const { q, storage } = make([]);
  assert.equal(q.enqueue(op('a')), true);
  assert.equal(q.enqueue(op('a')), false);
  assert.equal(q.counts().waiting, 1);
  assert.equal(createQueue({ storage, fetch: null, getAuth: null }).list().length, 1);
  assert.throws(() => q.enqueue({ table: 'budgets' }));
});

test('flush replays in order and removes each op only after the server accepted it', async () => {
  const { q, calls } = make([reply(201), reply(204), reply(201)]);
  ['a', 'b', 'c'].forEach(id => q.enqueue(op(id)));
  const result = await q.flush();
  assert.deepEqual(calls.map(c => JSON.parse(c.init.body).a), ['a', 'b', 'c']);
  assert.equal(result.sent, 3);
  assert.equal(q.list().length, 0);
});

test('offline (fetch throws) and 5xx keep every op and stop, preserving order', async () => {
  const { q, calls } = make([new TypeError('Failed to fetch'), reply(503), reply(201), reply(201)]);
  q.enqueue(op('a')); q.enqueue(op('b'));
  assert.equal((await q.flush()).stopped, 'network');
  assert.deepEqual(q.list().map(o => o.id), ['a', 'b']);
  assert.equal((await q.flush()).stopped, 'retry');
  assert.equal(calls.length, 2); // stopped at the first failing op, b was not attempted out of order
  assert.deepEqual(q.list().map(o => o.id), ['a', 'b']);
  assert.equal((await q.flush()).sent, 2);
  assert.equal(q.list().length, 0);
});

test('4xx is kept with its reason, never dropped, and later ops still go through', async () => {
  const { q } = make([reply(400, { message: 'new row violates check constraint' }), reply(201)]);
  q.enqueue(op('bad')); q.enqueue(op('good'));
  const result = await q.flush();
  assert.equal(result.sent, 1);
  assert.deepEqual(q.list().map(o => o.id), ['bad']);
  assert.deepEqual(q.rejected()[0].rejected, { status: 400, reason: 'new row violates check constraint' });
  assert.deepEqual(q.counts(), { waiting: 0, rejected: 1 });
  q.retryRejected();
  assert.deepEqual(q.counts(), { waiting: 1, rejected: 0 });
});

test('rejected ops are not re-sent on later flushes', async () => {
  const { q, calls } = make([reply(422, { message: 'nope' })]);
  q.enqueue(op('bad'));
  await q.flush(); await q.flush();
  assert.equal(calls.length, 1);
});

test('ops of another user and signed-out state are left untouched', async () => {
  const other = make([reply(201)]);
  other.q.enqueue(op('x', { userId: 'someone-else' }));
  assert.equal((await other.q.flush()).sent, 0);
  assert.equal(other.calls.length, 0);
  const out = make([], async () => null);
  out.q.enqueue(op('y'));
  assert.equal((await out.q.flush()).stopped, 'signed-out');
  assert.equal(out.q.list().length, 1);
});

test('an op enqueued while a flush is in flight is not lost, and concurrent flushes share one run', async () => {
  const storage = memory(); let release; const gate = new Promise(r => { release = r; }); let n = 0;
  const q = createQueue({ storage, getAuth: async () => auth, fetch: async () => { n++; await gate; return reply(201); } });
  q.enqueue(op('a'));
  const first = q.flush(), second = q.flush();
  assert.equal(first, second);
  await new Promise(r => setTimeout(r, 0));
  q.enqueue(op('b'));
  release(); await first;
  assert.deepEqual(q.list().map(o => o.id), ['b']);
  assert.equal(n, 1);
});

test('onChange reports counts', async () => {
  const seen = [], storage = memory();
  const q = createQueue({ storage, getAuth: async () => auth, fetch: async () => reply(201), onChange: c => seen.push(c.waiting) });
  q.enqueue(op('a')); await q.flush();
  assert.deepEqual(seen, [1, 0]);
});
