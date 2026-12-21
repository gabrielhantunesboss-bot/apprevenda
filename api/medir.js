// Recebe as contagens do site (visita, peça aberta, toque no WhatsApp, toque em Comprar).
// Não lê nem guarda IP, cookie ou navegador. Sempre responde 204: contar nunca pode atrapalhar a cliente.
import { rpc, uuidOk } from './_lib.js';

const TIPOS = new Set(['visita', 'peca', 'whats', 'comprar']);
const ORIGENS = new Set(['instagram', 'whatsapp', 'tiktok', 'facebook', 'busca', 'outro', 'direto']);

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).end();
  const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, SITE_TOKEN } = process.env;
  if (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY || !SITE_TOKEN) return res.status(204).end();
  // só o próprio site conta, e robô não conta
  const host = req.headers['x-forwarded-host'] || req.headers.host;
  if (req.headers.origin !== `https://${host}`) return res.status(204).end();
  if (/bot|crawl|spider|slurp|preview|headless|lighthouse/i.test(req.headers['user-agent'] || '')) return res.status(204).end();
  try {
    const b = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
    if (!TIPOS.has(b.tipo) || !uuidOk(b.visita)) return res.status(204).end();
    const peca = /^[a-z0-9-]{1,80}$/.test(b.peca || '') ? b.peca : null;
    if (b.tipo === 'peca' && !peca) return res.status(204).end();
    await rpc('site_medir', {
      p_tipo: b.tipo, p_visita: b.visita, p_peca: peca,
      p_codigo: peca && /^\d{1,14}[PMG]?$/.test(b.codigo || '') ? b.codigo : null,
      p_origem: ORIGENS.has(b.origem) ? b.origem : 'outro',
      p_aparelho: b.aparelho === 'celular' ? 'celular' : 'computador'
    }, true);
  } catch (e) {
    console.error('medir', e.message);
  }
  return res.status(204).end();
}
