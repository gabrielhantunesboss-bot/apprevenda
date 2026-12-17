// A página consulta aqui a cada poucos segundos. Se o aviso do Mercado Pago atrasar,
// esta rota confere direto no Mercado Pago e registra a venda.
import { rpc, mp, configurado, processarPagamento, uuidOk } from './_lib.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  const r = String(req.query.r || '');
  if (!configurado() || !uuidOk(r)) return res.status(400).json({ erro: 'Reserva inválida' });
  try {
    const [info] = await rpc('site_reserva_info', { p_reserva: r }, true) || [];
    if (!info) return res.status(404).json({ erro: 'Reserva não encontrada' });
    if (info.status === 'pendente' && info.payment_id) {
      const out = await processarPagamento(info.payment_id);
      if (out.status === 'pago' || out.status === 'conflito') return res.status(200).json({ status: out.status });
    }
    if (info.status === 'expirado' && info.payment_id) {
      // tempo da reserva acabou: cancela o Pix para ninguém pagar depois (melhor esforço)
      mp(`/v1/payments/${info.payment_id}`, { method: 'PUT', body: { status: 'cancelled' } }).catch(() => {});
    }
    const vivo = info.status === 'pendente' && new Date(info.expira_em) < new Date() ? 'expirado' : info.status;
    return res.status(200).json({ status: vivo, expira: info.expira_em });
  } catch (e) {
    console.error('status', e.message);
    return res.status(200).json({ status: 'pendente' });
  }
}
