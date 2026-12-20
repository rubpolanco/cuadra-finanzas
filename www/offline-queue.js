'use strict';

// Offline write queue for the web app. No DOM, no globals: storage and fetch are injected,
// so it runs under plain node (tests/offline-queue.test.mjs) and in the browser (window.CuadraQueue).
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.CuadraQueue = api;
})(typeof self !== 'undefined' ? self : globalThis, function () {
  const KEY = 'cuadra-write-queue';

  // 'ok' | 'retry' (offline, 5xx, auth refresh, throttling: keep the op and try later) | 'reject' (other 4xx: server said no)
  const classify = status => {
    if (status >= 200 && status < 300) return 'ok';
    if (!status || status >= 500 || status === 401 || status === 408 || status === 429) return 'retry';
    return 'reject';
  };

  const filter = match => Object.entries(match || {}).map(([col, value]) => `${encodeURIComponent(col)}=eq.${encodeURIComponent(value)}`);

  // op: { id, userId, table, method: 'upsert'|'update'|'delete', body, match, onConflict }
  const toRequest = (op, { url, key, token }) => {
    if (!/^[a-z_]+$/.test(op.table)) throw new Error('Invalid table');
    const headers = { apikey: key, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
    const query = [];
    let method = 'POST';
    if (op.method === 'upsert') {
      if (op.onConflict) query.push(`on_conflict=${encodeURIComponent(op.onConflict)}`);
      headers.Prefer = 'resolution=merge-duplicates,return=minimal';
    } else if (op.method === 'update' || op.method === 'delete') {
      const parts = filter(op.match);
      if (!parts.length) throw new Error('update/delete needs a match'); // never send an unfiltered PATCH/DELETE
      query.push(...parts);
      method = op.method === 'update' ? 'PATCH' : 'DELETE';
      headers.Prefer = 'return=minimal';
    } else throw new Error('Invalid method');
    return { url: `${url}/rest/v1/${op.table}${query.length ? `?${query.join('&')}` : ''}`, init: { method, headers, body: op.method === 'delete' ? undefined : JSON.stringify(op.body) } };
  };

  const reasonOf = async response => {
    try { const data = await response.json(); return String(data.message || data.error || data.hint || response.statusText || response.status); }
    catch { return String(response.statusText || response.status); }
  };

  // getAuth() -> { url, key, token, userId } or null when signed out. Ops of other users stay untouched.
  const createQueue = ({ storage, fetch, getAuth, key = KEY, onChange = () => {} }) => {
    let flushing = null;
    const load = () => { try { const list = JSON.parse(storage.getItem(key) || '[]'); return Array.isArray(list) ? list : []; } catch { return []; } };
    const save = list => { storage.setItem(key, JSON.stringify(list)); onChange(counts(list)); }; // throws on quota: caller must surface it
    const counts = (list = load()) => ({ waiting: list.filter(op => !op.rejected).length, rejected: list.filter(op => op.rejected).length });
    const update = (id, change) => save(load().map(op => op.id === id ? change(op) : op)); // re-read so ops added mid-flush survive

    const enqueue = op => {
      if (!op || !op.id) throw new Error('Op id required');
      const list = load();
      if (list.some(item => item.id === op.id)) return false;
      save([...list, { ...op, queuedAt: new Date().toISOString() }]);
      return true;
    };

    const flushOnce = async () => {
      const auth = await getAuth();
      if (!auth) return { sent: 0, stopped: 'signed-out' };
      let sent = 0;
      for (const op of load()) {
        if (op.rejected || op.userId !== auth.userId) continue;
        let response;
        try { const { url, init } = toRequest(op, auth); response = await fetch(url, init); }
        catch { return { sent, stopped: 'network' }; }
        const verdict = classify(response.status);
        if (verdict === 'ok') { save(load().filter(item => item.id !== op.id)); sent++; } // removed only after the server accepted it
        else if (verdict === 'retry') return { sent, stopped: 'retry' };
        else { const reason = await reasonOf(response); update(op.id, item => ({ ...item, rejected: { status: response.status, reason } })); } // kept, never dropped
      }
      return { sent, stopped: null };
    };

    const flush = () => flushing || (flushing = flushOnce().finally(() => { flushing = null; }));

    return {
      enqueue, flush, counts,
      list: load,
      rejected: () => load().filter(op => op.rejected),
      retryRejected: () => save(load().map(({ rejected, ...op }) => op)),
      discard: id => save(load().filter(op => op.id !== id)) // only ever called by an explicit user action
    };
  };

  return { KEY, classify, toRequest, createQueue };
});
