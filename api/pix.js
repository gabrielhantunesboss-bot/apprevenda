// Gera o Pix de uma peça e segura a peça por alguns minutos.
import { rpc, mp, configurado } from './_lib.js';
import { randomUUID } from 'node:crypto';

const limpa = (s, n) => String(s || '').replace(/[<>]/g, '').trim().slice(0, n);

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ erro: 'Use POST' });
  if (!configurado()) return res.status(503).json({ erro: 'Pagamento pelo site ainda não está ativo.' });

  const b = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const codigo = limpa(b.codigo, 20).replace(/\D/g, '');
  const nome = limpa(b.nome, 120), tel = limpa(b.tel, 20).replace(/\D/g, ''), email = limpa(b.email, 160).toLowerCase();
  const peca = limpa(b.peca, 120), banho = limpa(b.banho, 40);
  if (!codigo || !peca) return res.status(400).json({ erro: 'Peça inválida.' });
  if (nome.length < 2) return res.status(400).json({ erro: 'Escreva seu nome.' });
  if (tel.length < 10) return res.status(400).json({ erro: 'Escreva seu WhatsApp com DDD.' });
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return res.status(400).json({ erro: 'Escreva um e-mail válido.' });

  let reserva;
  try {
    [reserva] = await rpc('site_reservar', { p_codigo: codigo, p_nome: nome, p_tel: tel, p_email: email, p_peca: peca, p_banho: banho }, true);
  } catch (e) {
    if (/indisponivel/.test(e.message)) return res.status(409).json({ erro: 'Essa peça acabou de ser reservada por outra pessoa. Tente de novo em alguns minutos ou fale com a Fabi.' });
    if (/sem preco/.test(e.message)) return res.status(409).json({ erro: 'Essa peça está sem preço no estoque. Fale com a Fabi pelo WhatsApp.' });
    console.error('reservar', e.message);
    return res.status(500).json({ erro: 'Não consegui reservar agora. Tente de novo.' });
  }

  const host = req.headers['x-forwarded-host'] || req.headers.host;
  // O Mercado Pago exige pelo menos 30 min de validade no Pix; a reserva no site é mais curta.
  const validade = new Date(Date.now() + 30 * 60 * 1000).toISOString().replace('Z', '+00:00');
  const [primeiro, ...resto] = nome.split(/\s+/);
  try {
    const p = await mp('/v1/payments', {
      method: 'POST', chave: reserva.reserva,
      body: {
        transaction_amount: Number(reserva.preco),
        description: `Fabi Semijoias - ${peca}${banho ? ' (' + banho + ')' : ''}`,
        payment_method_id: 'pix',
        external_reference: reserva.reserva,
        notification_url: `https://${host}/api/webhook`,
        date_of_expiration: validade,
        payer: { email, first_name: primeiro, last_name: resto.join(' ') || undefined }
      }
    });
    await rpc('site_vincular', { p_reserva: reserva.reserva, p_payment: String(p.id) }, true);
    const t = p.point_of_interaction?.transaction_data || {};
    return res.status(200).json({
      reserva: reserva.reserva, valor: Number(reserva.preco), expira: reserva.expira_em,
      copiaecola: t.qr_code, qr: t.qr_code_base64 ? `data:image/png;base64,${t.qr_code_base64}` : null
    });
  } catch (e) {
    console.error('mp pix', e.message, JSON.stringify(e.mp || {}));
    await rpc('site_cancelar', { p_reserva: reserva.reserva }, true).catch(() => {});
    return res.status(502).json({ erro: 'O Mercado Pago não gerou o Pix agora. Tente de novo em instantes.' });
  }
}
