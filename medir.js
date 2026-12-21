// Conta visitas do site sem identificar ninguém: sem cookie, sem IP, sem nome.
// Cada visita ganha um número sorteado que some quando a aba fecha.
// Para não contar um aparelho (o seu, por exemplo), abra o site uma vez com ?naocontar=1 (e ?naocontar=0 para voltar).
{
const q = new URLSearchParams(location.search);
const guarda = (s, k, v) => { try { return v === undefined ? s().getItem(k) : (s().setItem(k, v), v) } catch { return null } };
const local = () => localStorage, aba = () => sessionStorage;
if (q.has('naocontar')) {
  const nao = q.get('naocontar') !== '0';
  guarda(local, 'fabi-naocontar', nao ? '1' : '0');
  addEventListener('DOMContentLoaded', () => {
    const d = document.createElement('p');
    d.setAttribute('role', 'status');
    d.style.cssText = 'position:fixed;z-index:99;left:16px;right:16px;bottom:16px;margin:0 auto;max-width:420px;padding:14px 18px;background:#2d241c;color:#fff;font:400 15px/1.4 Jost,sans-serif;text-align:center';
    d.textContent = nao ? 'Pronto: as visitas deste aparelho não entram mais na conta.' : 'Pronto: as visitas deste aparelho voltaram a contar.';
    document.body.append(d); setTimeout(() => d.remove(), 6000);
  });
}
const fora = guarda(local, 'fabi-naocontar') === '1';

// De onde a pessoa veio, em grupos largos (nunca o endereço completo)
const origem = () => {
  const u = (q.get('utm_source') || '').toLowerCase();
  let h = ''; try { h = document.referrer ? new URL(document.referrer).hostname.toLowerCase() : '' } catch {}
  if (h === location.hostname) h = '';
  const t = u || h, ua = navigator.userAgent;
  if (/instagram|^ig$/.test(t) || (!t && /Instagram/i.test(ua))) return 'instagram';
  if (/whatsapp|wa\.me/.test(t)) return 'whatsapp';
  if (/tiktok/.test(t) || (!t && /TikTok|musical_ly/i.test(ua))) return 'tiktok';
  if (/facebook|^fb$|(^|\.)fb\./.test(t) || (!t && /FBAN|FBAV/i.test(ua))) return 'facebook';
  if (/google|bing|duckduckgo|yahoo/.test(t)) return 'busca';
  return t ? 'outro' : 'direto';
};

const MEIA_HORA = 30 * 60 * 1000;
let v = null;
const visita = () => {
  if (!v) { try { v = JSON.parse(guarda(aba, 'fabi-visita')) } catch {} }
  const nova = !v || Date.now() - v.t > MEIA_HORA;
  if (nova) v = { id: crypto.randomUUID(), origem: v ? v.origem : origem() };
  v.t = Date.now();
  guarda(aba, 'fabi-visita', JSON.stringify(v));
  return nova;
};
const envia = (tipo, peca, codigo) => {
  const corpo = JSON.stringify({ tipo, peca, codigo, visita: v.id, origem: v.origem, aparelho: matchMedia('(max-width:760px)').matches ? 'celular' : 'computador' });
  fetch('api/medir', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: corpo, keepalive: true }).catch(() => {});
};
// tipo: visita | peca | whats | comprar. Nunca pode atrapalhar o site: qualquer erro é ignorado.
window.medir = (tipo, peca = '', codigo = '') => {
  if (fora) return;
  try { if (visita() && tipo !== 'visita') envia('visita'); envia(tipo, peca, codigo) } catch {}
};
if (!fora) try { if (visita()) envia('visita') } catch {}
}
