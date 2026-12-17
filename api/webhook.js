// Aviso do Mercado Pago quando um pagamento muda. Conferimos sempre na API antes de dar baixa.
import { configurado, processarPagamento } from './_lib.js';

export default async function handler(req, res) {
  if (!configurado()) return res.status(200).send('ok');
  const b = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const tipo = b.type || b.topic || req.query.type || req.query.topic;
  const id = b?.data?.id || req.query['data.id'] || req.query.id || (typeof b.resource === 'string' ? b.resource.split('/').pop() : '');
  if (tipo !== 'payment' || !/^\d+$/.test(String(id || ''))) return res.status(200).send('ok');
  try {
    const out = await processarPagamento(String(id));
    console.log('webhook', id, JSON.stringify(out));
    return res.status(200).send('ok');
  } catch (e) {
    console.error('webhook', id, e.message);
    return res.status(500).send('erro'); // o Mercado Pago tenta de novo
  }
}
