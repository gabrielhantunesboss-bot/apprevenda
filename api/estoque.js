// Estoque público do site: código, preço e quantas peças estão livres agora.
import { rpc, configurado } from './_lib.js';
import { CODIGOS } from './_codigos.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (!configurado()) {
    const faltam = ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'MP_ACCESS_TOKEN', 'SITE_TOKEN'].filter(k => !process.env[k]);
    return res.status(200).json({ ativo: false, pecas: {}, motivo: 'Faltam na Vercel: ' + faltam.join(', ') });
  }
  try {
    // a versão nova da função exige a senha do site; a antiga (sem senha) fica de reserva
    const linhas = await rpc('site_estoque', {}, true).catch(() => rpc('site_estoque'));
    const pecas = {};
    for (const l of linhas || []) if (CODIGOS.has(l.codigo)) pecas[l.codigo] = { preco: Number(l.preco) || 0, disponivel: l.disponivel, reservado: l.reservado };
    res.status(200).json({ ativo: true, pecas });
  } catch (e) {
    console.error('estoque', e.message);
    res.status(200).json({ ativo: false, pecas: {}, motivo: 'Banco respondeu: ' + String(e.message).slice(0, 160) });
  }
}
