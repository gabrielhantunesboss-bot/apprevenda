// Tabela de entrega do site. Para mudar um preço, troque o número aqui e faça o push.
// A conta é feita no servidor, então o valor que a cliente paga é sempre o desta tabela.

export const FRETE = {
  // Retirada com a Fabi: sem custo
  retirada: { rotulo: 'Retirar com a Fabi', valor: 0, prazo: 'Combinado pelo WhatsApp' },

  // Entrega em mãos na cidade da Fabi (CEPs que começam com estes números)
  local: {
    rotulo: 'Entrega em mãos em Mirassol', valor: 8, prazo: 'Em até 2 dias úteis',
    ceps: ['1513'] // Mirassol: 15130-000 a 15139-999
  },

  // Correios, preço fixo por região (o envio sai do interior de SP).
  // A região vem do 1º dígito do CEP: 0 e 1 = SP; 2 RJ/ES; 3 MG; 8 PR/SC; 9 RS; 4-7 Norte, Nordeste e Centro-Oeste.
  correios: {
    rotulo: 'Correios',
    regioes: [
      { nome: 'estado de SP', digitos: '01', valor: 22, prazo: '3 a 6 dias úteis após a postagem' },
      { nome: 'Sudeste e Sul', digitos: '2389', valor: 28, prazo: '4 a 8 dias úteis após a postagem' },
      { nome: 'demais regiões', digitos: '4567', valor: 35, prazo: '6 a 12 dias úteis após a postagem' }
    ]
  }
};

export const soDigitos = s => String(s || '').replace(/\D/g, '');

// Opções de entrega para um CEP (sem CEP, só a retirada)
export function opcoes(cep) {
  const c = soDigitos(cep);
  const out = [{ tipo: 'retirada', rotulo: FRETE.retirada.rotulo, valor: FRETE.retirada.valor, prazo: FRETE.retirada.prazo }];
  if (c.length !== 8) return out;
  if (FRETE.local.ceps.some(p => c.startsWith(p)))
    out.push({ tipo: 'local', rotulo: FRETE.local.rotulo, valor: FRETE.local.valor, prazo: FRETE.local.prazo });
  const r = FRETE.correios.regioes.find(x => x.digitos.includes(c[0]));
  if (r) out.push({ tipo: 'correios', rotulo: `${FRETE.correios.rotulo} (${r.nome})`, valor: r.valor, prazo: r.prazo });
  return out;
}

// Confere a escolha da cliente e devolve o frete, ou um erro para mostrar na tela
export function validaEntrega(e = {}) {
  const limpa = (s, n) => String(s || '').replace(/[<>]/g, '').trim().slice(0, n);
  const tipo = limpa(e.tipo, 20);
  if (tipo === 'retirada') return { tipo, valor: 0, rotulo: FRETE.retirada.rotulo, endereco: null };
  const cep = soDigitos(e.cep);
  if (cep.length !== 8) return { erro: 'Escreva o CEP de entrega com 8 números.' };
  const op = opcoes(cep).find(o => o.tipo === tipo);
  if (!op) return { erro: tipo === 'local' ? 'A entrega em mãos é só para a cidade da Fabi. Escolha os Correios.' : 'Escolha uma forma de entrega.' };
  const endereco = {
    cep, rua: limpa(e.rua, 120), numero: limpa(e.numero, 20), compl: limpa(e.compl, 60),
    bairro: limpa(e.bairro, 80), cidade: limpa(e.cidade, 80), uf: limpa(e.uf, 2).toUpperCase()
  };
  if (endereco.rua.length < 3) return { erro: 'Escreva a rua do endereço de entrega.' };
  if (!endereco.numero) return { erro: 'Escreva o número do endereço (ou "s/n").' };
  if (endereco.cidade.length < 2) return { erro: 'Escreva a cidade de entrega.' };
  if (!/^[A-Z]{2}$/.test(endereco.uf)) return { erro: 'Escreva o estado (UF) com 2 letras.' };
  return { tipo, valor: op.valor, rotulo: op.rotulo, endereco };
}

export const enderecoTexto = a => a
  ? `${a.rua}, ${a.numero}${a.compl ? ' - ' + a.compl : ''}${a.bairro ? ', ' + a.bairro : ''}, ${a.cidade}/${a.uf}, CEP ${a.cep.slice(0, 5)}-${a.cep.slice(5)}`
  : '';
