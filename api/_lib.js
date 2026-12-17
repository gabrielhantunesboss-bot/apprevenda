// Funções compartilhadas pelo Pix do site. Arquivos que começam com _ não viram rota na Vercel.
const env = () => {
  const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, MP_ACCESS_TOKEN, SITE_TOKEN } = process.env;
  return { SUPABASE_URL: (SUPABASE_URL || '').replace(/\/$/, ''), SUPABASE_PUBLISHABLE_KEY, MP_ACCESS_TOKEN, SITE_TOKEN };
};

export const configurado = () => {
  const e = env();
  return !!(e.SUPABASE_URL && e.SUPABASE_PUBLISHABLE_KEY && e.MP_ACCESS_TOKEN && e.SITE_TOKEN);
};

// Chama uma função do banco (Supabase RPC) com a chave publicável.
// As funções que mexem em estoque exigem a senha do site (SITE_TOKEN).
export async function rpc(nome, args = {}, comSenha = false) {
  const e = env();
  const corpo = comSenha ? { p_token: e.SITE_TOKEN, ...args } : args;
  const r = await fetch(`${e.SUPABASE_URL}/rest/v1/rpc/${nome}`, {
    method: 'POST',
    headers: { apikey: e.SUPABASE_PUBLISHABLE_KEY, Authorization: `Bearer ${e.SUPABASE_PUBLISHABLE_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(corpo)
  });
  const txt = await r.text();
  let data = null; try { data = txt ? JSON.parse(txt) : null; } catch { data = txt; }
  if (!r.ok) { const err = new Error((data && data.message) || `Banco respondeu ${r.status}`); err.status = r.status; throw err; }
  return data;
}

// Chama a API do Mercado Pago com o Access Token (fica só na Vercel)
export async function mp(caminho, { method = 'GET', body, chave } = {}) {
  const e = env();
  const headers = { Authorization: `Bearer ${e.MP_ACCESS_TOKEN}` };
  if (body) headers['Content-Type'] = 'application/json';
  if (chave) headers['X-Idempotency-Key'] = chave;
  const r = await fetch(`https://api.mercadopago.com${caminho}`, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const data = await r.json().catch(() => ({}));
  if (!r.ok) { const err = new Error(data.message || `Mercado Pago respondeu ${r.status}`); err.status = r.status; err.mp = data; throw err; }
  return data;
}

// Confere no Mercado Pago e, se aprovado, registra a venda no app.
// Nunca confia no que chega de fora: sempre busca o pagamento pelo id.
export async function processarPagamento(paymentId) {
  const p = await mp(`/v1/payments/${encodeURIComponent(paymentId)}`);
  const reserva = p.external_reference;
  if (!reserva || !/^[0-9a-f-]{36}$/i.test(reserva)) return { ignorado: true };
  if (p.status !== 'approved') return { reserva, status: p.status };
  const st = await rpc('site_confirmar', { p_reserva: reserva, p_payment: String(p.id), p_valor: p.transaction_amount }, true);
  return { reserva, status: st };
}

export const uuidOk = s => typeof s === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
