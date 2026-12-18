'use strict';

(() => {
  const config = window.CUADRA_CONFIG || {};
  const available = Boolean(config.supabaseUrl && config.supabaseAnonKey && window.supabase?.createClient);
  let client = null;
  let user = null;

  const emit = (status, extra = {}) => window.dispatchEvent(new CustomEvent('cuadra:cloud', {
    detail: { status, available, user, ...extra }
  }));

  const requireUser = () => {
    if (!client || !user) throw new Error('Inicia sesión para sincronizar tus datos.');
  };

  const toCents = value => {
    const cents = Math.round(Number(value) * 100);
    if (!Number.isFinite(cents)) throw new Error('Monto no válido.');
    return cents;
  };

  const fingerprint = transaction => transaction.signature || [
    String(transaction.merchant || '').trim().toLowerCase(),
    Number(transaction.amount),
    transaction.account,
    transaction.date || new Date().toISOString().slice(0, 10)
  ].join('|');

  const toRow = transaction => ({
    user_id: user.id,
    merchant: String(transaction.merchant).trim().slice(0, 160),
    category: String(transaction.category || 'Sin categoría').slice(0, 80),
    account_name: String(transaction.account || 'Sin cuenta').slice(0, 120),
    amount_cents: toCents(transaction.amount),
    currency: transaction.currency === 'USD' ? 'USD' : 'DOP',
    occurred_on: transaction.date || new Date().toISOString().slice(0, 10),
    reviewed: Boolean(transaction.review),
    tags: Array.isArray(transaction.tags) ? transaction.tags.map(tag => String(tag).trim().slice(0, 40)).filter(Boolean).slice(0, 10) : [],
    splits: Array.isArray(transaction.splits) ? transaction.splits.map(split => ({ category: String(split.category || '').slice(0, 80), amount: toCents(split.amount) / 100 })).filter(split => split.category && split.amount > 0).slice(0, 12) : [],
    fingerprint: fingerprint(transaction).slice(0, 300)
  });

  const fromRow = row => ({
    id: row.id,
    merchant: row.merchant,
    detail: `${new Intl.DateTimeFormat('es-DO', { day: 'numeric', month: 'short' }).format(new Date(`${row.occurred_on}T12:00:00`))} · sincronizado`,
    category: row.category,
    account: row.account_name,
    amount: Number(row.amount_cents) / 100,
    currency: row.currency,
    mark: row.merchant.slice(0, 2).toUpperCase(),
    review: row.reviewed,
    tags: row.tags || [],
    splits: row.splits || [],
    date: row.occurred_on,
    createdAt: new Date(row.created_at).getTime(),
    signature: row.fingerprint
  });

  const listTransactions = async () => {
    requireUser();
    const { data, error } = await client.from('transactions').select('*').order('occurred_on', { ascending: false }).order('created_at', { ascending: false }).limit(1000);
    if (error) throw error;
    return data.map(fromRow);
  };

  const saveTransaction = async transaction => {
    requireUser();
    const { data, error } = await client.from('transactions').upsert(toRow(transaction), { onConflict: 'user_id,fingerprint' }).select().single();
    if (error) throw error;
    return fromRow(data);
  };

  const importTransactions = async transactions => {
    requireUser();
    if (!transactions.length) return [];
    const { data, error } = await client.from('transactions').upsert(transactions.map(toRow), { onConflict: 'user_id,fingerprint' }).select();
    if (error) throw error;
    return data.map(fromRow);
  };

  const markAllReviewed = async () => {
    requireUser();
    const { error } = await client.from('transactions').update({ reviewed: true, updated_at: new Date().toISOString() }).eq('user_id', user.id);
    if (error) throw error;
  };

  const markReviewed = async id => {
    requireUser();
    const { error } = await client.from('transactions').update({ reviewed: true, updated_at: new Date().toISOString() }).eq('id', id).eq('user_id', user.id);
    if (error) throw error;
  };

  const accountFromRow = row => ({ id: row.id, name: row.name, institution: row.institution, type: row.account_type, currency: row.currency, country: row.country, balance: Number(row.balance_cents) / 100, last4: row.last_four || '', origin: row.origin, lastReconciledAt: row.last_reconciled_at || '' });
  const accountToRow = account => ({ user_id: user.id, name: String(account.name).trim().slice(0, 120), institution: String(account.institution).trim().slice(0, 120), account_type: account.type, currency: account.currency, country: account.country, balance_cents: toCents(account.balance), last_four: account.last4 || null, origin: account.origin, last_reconciled_at: account.lastReconciledAt || null });
  const debtFromRow = row => ({ id: row.id, name: row.name, type: row.debt_type, currency: row.currency, original: Number(row.original_balance_cents) / 100, balance: Number(row.current_balance_cents) / 100, apr: Number(row.apr), minimum: Number(row.minimum_payment_cents) / 100, dueDay: row.due_day, closingDay: row.closing_day });
  const debtToRow = debt => ({ user_id: user.id, name: String(debt.name).trim().slice(0, 120), debt_type: debt.type, currency: debt.currency, original_balance_cents: toCents(debt.original), current_balance_cents: toCents(debt.balance), apr: Number(debt.apr || 0), minimum_payment_cents: toCents(debt.minimum || 0), due_day: Number(debt.dueDay) || null, closing_day: Number(debt.closingDay) || null });
  const listAccounts = async () => { requireUser(); const { data, error } = await client.from('financial_accounts').select('*').order('created_at'); if (error) throw error; return data.map(accountFromRow); };
  const saveAccount = async account => { requireUser(); const row = accountToRow(account); if (account.id) row.id = account.id; const { data, error } = await client.from('financial_accounts').upsert(row).select().single(); if (error) throw error; return accountFromRow(data); };
  const listDebts = async () => { requireUser(); const { data, error } = await client.from('debts').select('*').order('apr', { ascending: false }); if (error) throw error; return data.map(debtFromRow); };
  const saveDebt = async debt => { requireUser(); const row = debtToRow(debt); if (debt.id) row.id = debt.id; const { data, error } = await client.from('debts').upsert(row).select().single(); if (error) throw error; return debtFromRow(data); };
  const recordDebtPayment = async payment => { requireUser(); const { data, error } = await client.rpc('record_debt_payment', { p_debt: payment.debtId, p_account: payment.accountId || null, p_amount_cents: toCents(payment.amount), p_paid_on: payment.date, p_note: payment.note || null }); if (error) throw error; return debtFromRow(data); };
  const transferFromRow = row => ({ id: row.id, fromId: row.from_account_id, toId: row.to_account_id, amount: Number(row.source_amount_cents) / 100, received: Number(row.destination_amount_cents) / 100, currency: row.source_currency, destinationCurrency: row.destination_currency, date: row.transferred_on, note: row.note || '' });
  const listTransfers = async () => { requireUser(); const { data, error } = await client.from('account_transfers').select('*').order('transferred_on', { ascending: false }).order('created_at', { ascending: false }).limit(100); if (error) throw error; return data.map(transferFromRow); };
  const recordAccountTransfer = async transfer => { requireUser(); const { data, error } = await client.rpc('record_account_transfer', { p_from: transfer.fromId, p_to: transfer.toId, p_source_cents: toCents(transfer.amount), p_destination_cents: toCents(transfer.received), p_transferred_on: transfer.date, p_note: transfer.note || null }); if (error) throw error; return data; };
  const recurringFromRow = row => ({ id: row.id, name: row.name, amount: Number(row.amount_cents) / 100, currency: row.currency, category: row.category, accountId: row.account_id || '', type: row.item_type, frequency: row.frequency, nextOn: row.next_on, active: row.active });
  const recurringToRow = item => ({ user_id: user.id, name: String(item.name).trim().slice(0, 120), amount_cents: toCents(item.amount), currency: item.currency, category: String(item.category).slice(0, 80), account_id: item.accountId || null, item_type: item.type, frequency: item.frequency, next_on: item.nextOn, active: Boolean(item.active) });
  const listRecurring = async () => { requireUser(); const { data, error } = await client.from('recurring_items').select('*').order('next_on'); if (error) throw error; return data.map(recurringFromRow); };
  const saveRecurring = async item => { requireUser(); const row = recurringToRow(item); if (item.id) row.id = item.id; const { data, error } = await client.from('recurring_items').upsert(row).select().single(); if (error) throw error; return recurringFromRow(data); };

  const budgetFromRow = row => ({ month: row.month, category: row.category, planned: Number(row.planned_cents) / 100, rollover: Boolean(row.rollover) });
  const listBudgets = async month => { requireUser(); const { data, error } = await client.from('budgets').select('*').eq('month', month); if (error) throw error; return data.map(budgetFromRow); };
  const saveBudget = async budget => { requireUser(); const { data, error } = await client.from('budgets').upsert({ user_id: user.id, month: budget.month, category: String(budget.category).slice(0, 80), planned_cents: toCents(budget.planned), rollover: Boolean(budget.rollover), updated_at: new Date().toISOString() }, { onConflict: 'user_id,month,category' }).select().single(); if (error) throw error; return budgetFromRow(data); };

  const ruleFromRow = row => ({ id: row.id, merchant: row.merchant_contains, category: row.category, account: row.account_name || '', tags: row.tags || [] });
  const listTransactionRules = async () => { requireUser(); const { data, error } = await client.from('transaction_rules').select('*').order('created_at'); if (error) throw error; return data.map(ruleFromRow); };
  const saveTransactionRule = async rule => { requireUser(); const row = { user_id: user.id, merchant_contains: String(rule.merchant).trim().toLowerCase().slice(0, 120), category: String(rule.category).slice(0, 80), account_name: String(rule.account || '').slice(0, 120) || null, tags: Array.isArray(rule.tags) ? rule.tags.slice(0, 10) : [], updated_at: new Date().toISOString() }; if (rule.id) row.id = rule.id; const { data, error } = await client.from('transaction_rules').upsert(row).select().single(); if (error) throw error; return ruleFromRow(data); };
  const deleteTransactionRule = async id => { requireUser(); const { error } = await client.from('transaction_rules').delete().eq('id', id).eq('user_id', user.id); if (error) throw error; };
  const snapshotFromRow = row => ({ on: row.snapshot_on, assets: Number(row.assets_cents) / 100, debt: Number(row.debt_cents) / 100, net: Number(row.net_cents) / 100 });
  const listNetWorthSnapshots = async () => { requireUser(); const { data, error } = await client.from('networth_snapshots').select('*').order('snapshot_on', { ascending: true }).limit(120); if (error) throw error; return data.map(snapshotFromRow); };
  const saveNetWorthSnapshot = async snapshot => { requireUser(); const { data, error } = await client.from('networth_snapshots').upsert({ user_id: user.id, snapshot_on: snapshot.on, assets_cents: toCents(snapshot.assets), debt_cents: toCents(snapshot.debt), net_cents: toCents(snapshot.net) }, { onConflict: 'user_id,snapshot_on' }).select().single(); if (error) throw error; return snapshotFromRow(data); };

  const goalFromRow = row => ({ id: row.id, name: row.name, target: Number(row.target_cents) / 100, current: Number(row.current_cents) / 100, currency: row.currency, deadline: row.deadline || '', photo: row.photo_url || '' });
  const goalToRow = goal => ({ user_id: user.id, name: String(goal.name).trim().slice(0, 120), target_cents: toCents(goal.target), current_cents: toCents(goal.current || 0), currency: goal.currency, deadline: goal.deadline || null, photo_url: goal.photo ? String(goal.photo).slice(0, 400000) : null, updated_at: new Date().toISOString() });
  const listGoals = async () => { requireUser(); const { data, error } = await client.from('savings_goals').select('*').order('created_at'); if (error) throw error; return data.map(goalFromRow); };
  const saveGoal = async goal => { requireUser(); const row = goalToRow(goal); if (goal.id) row.id = goal.id; const { data, error } = await client.from('savings_goals').upsert(row).select().single(); if (error) throw error; return goalFromRow(data); };
  const deleteGoal = async id => { requireUser(); const { error } = await client.from('savings_goals').delete().eq('id', id); if (error) throw error; };

  const inviteCode = () => Array.from(crypto.getRandomValues(new Uint8Array(6))).map(byte => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[byte % 32]).join('');
  const householdFromRow = row => ({ id: row.id, name: row.name, ownerId: row.owner_id, inviteCode: row.invite_code });
  const listHouseholds = async () => {
    requireUser();
    const { data: memberships, error } = await client.from('household_members').select('household_id').eq('user_id', user.id);
    if (error) throw error;
    if (!memberships.length) return [];
    const { data, error: householdError } = await client.from('households').select('*').in('id', memberships.map(row => row.household_id)).order('created_at');
    if (householdError) throw householdError;
    return data.map(householdFromRow);
  };
  const createHousehold = async name => {
    requireUser();
    const { data, error } = await client.from('households').insert({ owner_id: user.id, name: String(name).trim().slice(0, 120), invite_code: inviteCode() }).select().single();
    if (error) throw error;
    const { error: memberError } = await client.from('household_members').insert({ household_id: data.id, user_id: user.id, role: 'owner' });
    if (memberError) throw memberError;
    return householdFromRow(data);
  };
  const joinHousehold = async code => {
    requireUser();
    const { data, error } = await client.rpc('join_household_by_code', { p_code: String(code || '').trim().toUpperCase() });
    if (error) throw error;
    const { data: household, error: fetchError } = await client.from('households').select('*').eq('id', data).single();
    if (fetchError) throw fetchError;
    return householdFromRow(household);
  };
  const listHouseholdMembers = async householdId => { requireUser(); const { data, error } = await client.from('household_members').select('user_id,role').eq('household_id', householdId); if (error) throw error; return data; };
  const expenseFromRow = row => ({ id: row.id, householdId: row.household_id, merchant: row.merchant, category: row.category, amount: Number(row.amount_cents) / 100, date: row.occurred_on, paidBy: row.user_id });
  const listSharedExpenses = async householdId => { requireUser(); const { data, error } = await client.from('shared_expenses').select('*').eq('household_id', householdId).order('occurred_on', { ascending: false }).limit(200); if (error) throw error; return data.map(expenseFromRow); };
  const addSharedExpense = async expense => { requireUser(); const { data, error } = await client.from('shared_expenses').insert({ household_id: expense.householdId, user_id: user.id, merchant: String(expense.merchant).trim().slice(0, 160), category: String(expense.category || 'Sin categoría').slice(0, 80), amount_cents: toCents(expense.amount), occurred_on: expense.date }).select().single(); if (error) throw error; return expenseFromRow(data); };

  const ready = (async () => {
    if (!available) {
      emit('unconfigured');
      return null;
    }
    client = window.supabase.createClient(config.supabaseUrl, config.supabaseAnonKey, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
    });
    const { data, error } = await client.auth.getSession();
    if (error) emit('error', { error });
    user = data?.session?.user || null;
    emit(user ? 'authenticated' : 'anonymous');
    client.auth.onAuthStateChange((_event, session) => {
      user = session?.user || null;
      emit(user ? 'authenticated' : 'anonymous');
    });
    return user;
  })();

  window.cuadraCloud = Object.freeze({
    available,
    ready,
    listTransactions,
    saveTransaction,
    importTransactions,
    markAllReviewed,
    markReviewed,
    listAccounts,
    saveAccount,
    listDebts,
    saveDebt,
    recordDebtPayment,
    listTransfers,
    recordAccountTransfer,
    listRecurring,
    saveRecurring,
    listBudgets,
    saveBudget,
    listTransactionRules,
    saveTransactionRule,
    deleteTransactionRule,
    listNetWorthSnapshots,
    saveNetWorthSnapshot,
    listGoals,
    saveGoal,
    deleteGoal,
    listHouseholds,
    createHousehold,
    joinHousehold,
    listHouseholdMembers,
    listSharedExpenses,
    addSharedExpense,
    getUser: () => user,
    signIn: async (email, password) => {
      await ready;
      if (!client) throw new Error('La sincronización todavía no está configurada.');
      const { data, error } = await client.auth.signInWithPassword({ email, password });
      if (error) throw error;
      return data.user;
    },
    signUp: async (email, password) => {
      await ready;
      if (!client) throw new Error('La sincronización todavía no está configurada.');
      const { data, error } = await client.auth.signUp({ email, password, options: { emailRedirectTo: `${location.origin}/` } });
      if (error) throw error;
      return data;
    },
    signOut: async () => {
      if (!client) return;
      const { error } = await client.auth.signOut();
      if (error) throw error;
    }
  });
})();
