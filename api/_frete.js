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

  // Correios: preço fixo por faixa, a partir das cotações de 20/12/2026
  // (postagem pelo app dos Correios, caixa 4 x 12 x 16 cm, 0,3 kg, saindo de Mirassol).
  // Cotado: Rio Preto PAC 16,22 SEDEX 11,10 | SP capital 16,22 e 19,95 | RJ, Porto Alegre e Brasília 23,11 e 48,02
  //         Recife 46,99 e 74,01 | Manaus 64,50 e 84,89. Os valores abaixo arredondam para cima.
  // Desligado em 20/12/2026 (clientes são da região; envio para fora é combinado no WhatsApp).
  // Para voltar a oferecer PAC e SEDEX no site, troque para ativo: true.
  correios: {
    ativo: false,
    faixas: [
      { nome: 'estado de SP', ufs: ['SP'], pac: 16.90, sedex: 20.90, prazoPac: '5 a 7 dias úteis', prazoSedex: '1 a 3 dias úteis' },
      { nome: 'Sul, Sudeste e Centro-Oeste', ufs: ['RJ', 'ES', 'MG', 'PR', 'SC', 'RS', 'DF', 'GO', 'MS', 'MT'], pac: 23.90, sedex: 48.90, prazoPac: '6 a 9 dias úteis', prazoSedex: '2 a 4 dias úteis' },
      { nome: 'Nordeste', ufs: ['BA', 'SE', 'AL', 'PE', 'PB', 'RN', 'CE', 'PI', 'MA'], pac: 47.90, sedex: 74.90, prazoPac: '7 a 12 dias úteis', prazoSedex: '3 a 5 dias úteis' },
      { nome: 'Norte', ufs: ['PA', 'AP', 'AM', 'RR', 'AC', 'RO', 'TO'], pac: 64.90, sedex: 84.90, prazoPac: '15 a 20 dias úteis', prazoSedex: '3 a 6 dias úteis' }
    ]
  }
};

// Estado (UF) pelas faixas oficiais de CEP
const FAIXAS_CEP = [
  [1000, 19999, 'SP'], [20000, 28999, 'RJ'], [29000, 29999, 'ES'], [30000, 39999, 'MG'], [40000, 48999, 'BA'],
  [49000, 49999, 'SE'], [50000, 56999, 'PE'], [57000, 57999, 'AL'], [58000, 58999, 'PB'], [59000, 59999, 'RN'],
  [60000, 63999, 'CE'], [64000, 64999, 'PI'], [65000, 65999, 'MA'], [66000, 68899, 'PA'], [68900, 68999, 'AP'],
  [69000, 69299, 'AM'], [69300, 69399, 'RR'], [69400, 69899, 'AM'], [69900, 69999, 'AC'], [70000, 72799, 'DF'],
  [72800, 72999, 'GO'], [73000, 73699, 'DF'], [73700, 76799, 'GO'], [76800, 76999, 'RO'], [77000, 77999, 'TO'],
  [78000, 78899, 'MT'], [79000, 79999, 'MS'], [80000, 87999, 'PR'], [88000, 89999, 'SC'], [90000, 99999, 'RS']
];
export const ufDoCep = cep => {
  const n = Number(String(cep).slice(0, 5));
  const f = FAIXAS_CEP.find(([a, b]) => n >= a && n <= b);
  return f ? f[2] : null;
};

export const soDigitos = s => String(s || '').replace(/\D/g, '');

// Opções de entrega para um CEP (sem CEP, só a retirada)
export function opcoes(cep) {
  const c = soDigitos(cep);
  const out = [{ tipo: 'retirada', rotulo: FRETE.retirada.rotulo, valor: FRETE.retirada.valor, prazo: FRETE.retirada.prazo }];
  if (c.length !== 8) return out;
  if (FRETE.local.ceps.some(p => c.startsWith(p)))
    out.push({ tipo: 'local', rotulo: FRETE.local.rotulo, valor: FRETE.local.valor, prazo: FRETE.local.prazo });
  const uf = ufDoCep(c);
  const f = FRETE.correios.faixas.find(x => x.ufs.includes(uf));
  if (f && FRETE.correios.ativo) {
    out.push({ tipo: 'pac', rotulo: 'Correios PAC', valor: f.pac, prazo: `${f.prazoPac} após a postagem` });
    out.push({ tipo: 'sedex', rotulo: 'Correios SEDEX', valor: f.sedex, prazo: `${f.prazoSedex} após a postagem` });
  }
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
  if (!op) return { erro: tipo === 'local' ? 'A entrega em mãos é só para Mirassol. Escolha os Correios.' : 'Escolha uma forma de entrega.' };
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
