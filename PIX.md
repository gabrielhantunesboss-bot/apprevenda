# Pix no site: como ligar

O site funciona sem isso (pedido só pelo WhatsApp). Quando as 4 variáveis abaixo estiverem na Vercel, aparecem o preço, o botão **Comprar com Pix**, a reserva de 15 minutos e a baixa automática no app de gestão.

## 1. Banco (Supabase do app Vitrine)
1. Abra o SQL Editor do projeto e rode o arquivo `supabase/site-pix.sql` inteiro.
2. Rode `select id, nome from public.lojas;` e copie o id da loja da Fabi.
3. Invente uma senha longa para o site (ex.: 30 letras e números misturados). Rode, trocando os dois valores:
   ```sql
   insert into public.site_config (id, loja_id, token_hash)
   values (1, 'ID-DA-LOJA', encode(extensions.digest('SUA_SENHA_DO_SITE', 'sha256'), 'hex'))
   on conflict (id) do update set loja_id = excluded.loja_id, token_hash = excluded.token_hash;
   ```

## 2. Mercado Pago (conta da Fabi)
1. A conta precisa ter uma **chave Pix cadastrada** (app Mercado Pago > Pix > Minhas chaves).
2. Entre em https://www.mercadopago.com.br/developers/panel/app e crie uma aplicação (pagamentos online, Checkout Transparente).
3. Em **Credenciais de produção**, copie o **Access Token** (começa com `APP_USR-`). Ele é secreto: vai só na Vercel.

## 3. Vercel (projeto semijoiasfabi)
Settings > Environment Variables, para Production:

| Nome | Valor |
|---|---|
| `SUPABASE_URL` | o mesmo do projeto do app Vitrine |
| `SUPABASE_PUBLISHABLE_KEY` | a mesma chave publicável do app Vitrine |
| `MP_ACCESS_TOKEN` | o Access Token de produção do passo 2 |
| `SITE_TOKEN` | a senha que você inventou no passo 1 |

Depois: Deployments > os três pontinhos do último > **Redeploy**.

## 4. Conferir
- O preço vem do app de gestão (campo preço da peça), casado pelo código Gazin. Peça cujo código não existe no app continua só com WhatsApp.
- Teste: no app, mude o preço de uma peça para R$ 1,00, compre pelo site, veja a venda aparecer no app. Depois exclua a venda no app (o estoque volta), devolva o R$ 1 pelo Mercado Pago e volte o preço.

## Como funciona
- **Comprar com Pix** reserva a peça por 15 minutos e gera o QR Code. Quem abrir a peça nesse tempo vê "Reservada agora".
- O Mercado Pago avisa o site quando o Pix cai (`/api/webhook`), e a tela da cliente também confere a cada 4 segundos (`/api/status`). Os dois sempre consultam o pagamento direto no Mercado Pago antes de dar baixa.
- Pago: a peça sai do estoque e entram no app a venda, o recebimento (Pix) e a entrada no caixa. A cliente é reaproveitada pelo telefone ou criada.
- Não pagou em 15 min: a peça volta sozinha. O Mercado Pago só aceita Pix com no mínimo 30 min de validade, então se a cliente pagar entre 15 e 30 min e a peça ainda estiver livre, a venda vale. Se outra pessoa já levou, a reserva fica como **conflito** e a Fabi devolve o valor pelo Mercado Pago.
- Parcelado e fiado continuam pelo WhatsApp, lançados no app como sempre.

## Entrega e frete (20/12/2026)

Na compra pelo Pix, a cliente escolhe como receber: retirar com a Fabi (grátis), entrega em mãos em Mirassol (CEP 1513x) ou Correios (DESLIGADO em 20/12: para religar, ativo: true em api/_frete.js) (PAC ou SEDEX, preço por região, cotado em 20/12/2026). O frete entra no mesmo Pix.

1. **Antes de publicar**, rode `supabase/site-frete.sql` uma vez no Supabase > SQL Editor.
2. Os preços ficam em `api/_frete.js`. Para mudar um valor, troque o número e faça o push.
3. Quando o pagamento é aprovado, a venda no app guarda a entrega e o endereço, o endereço vai para as observações da cliente e o frete entra no caixa como uma entrada separada ("Frete pago pela cliente"). Ao pagar a postagem, lance a saída no caixa.

## Painel de desempenho (21/12/2026)

- `medir.js` conta visitas, peças abertas e toques em WhatsApp e Comprar, sem cookie, IP ou nome. `api/medir.js` grava no banco com o `SITE_TOKEN`.
- Rode `supabase/site-painel.sql` uma vez, com o seu e-mail do app no fim do arquivo. Só essa conta vê os números, na área **Site** do app Vitrine.
- Para não contar um navegador seu, abra o site nele uma vez com `?naocontar=1` no fim do endereço (`?naocontar=0` volta a contar).
