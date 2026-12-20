-- Fabi Semijoias: entrega e frete no Pix do site (20/12/2026)
-- Rodar UMA vez no Supabase > SQL Editor, ANTES de publicar o site com a escolha de entrega.
-- Pode rodar de novo sem problema.
-- O que muda:
--   1) cada reserva guarda a forma de entrega, o frete e o endereço;
--   2) o Pix passa a cobrar peça + frete;
--   3) quando o pagamento é aprovado, a venda no app guarda a entrega e o endereço,
--      o endereço vai para as observações da cliente e o frete entra no caixa como uma entrada separada.

alter table public.site_reservas add column if not exists entrega text not null default 'combinar';
alter table public.site_reservas add column if not exists entrega_rotulo text;
alter table public.site_reservas add column if not exists frete numeric(10,2) not null default 0;
alter table public.site_reservas add column if not exists endereco jsonb;

-- O servidor do site grava a entrega logo depois de reservar a peça
create or replace function public.site_entrega(p_token text, p_reserva uuid, p_tipo text, p_rotulo text, p_frete numeric, p_endereco jsonb)
returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.site_checa_token(p_token);
  if p_tipo not in ('retirada', 'local', 'pac', 'sedex') then raise exception 'entrega invalida'; end if;
  if coalesce(p_frete, -1) < 0 or p_frete > 500 then raise exception 'frete invalido'; end if;
  update public.site_reservas
     set entrega = p_tipo, entrega_rotulo = left(p_rotulo, 80), frete = p_frete, endereco = p_endereco
   where id = p_reserva and status = 'pendente' and payment_id is null;
end $$;

-- Pagamento aprovado: registra a venda no app e baixa a peça (agora conferindo peça + frete)
create or replace function public.site_confirmar(p_token text, p_reserva uuid, p_payment text, p_valor numeric)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_loja uuid; r public.site_reservas; v_peca record; v_cli text; v_venda text; v_rec text;
  v_hoje text := to_char((now() at time zone 'America/Sao_Paulo')::date, 'YYYY-MM-DD');
  v_ts bigint := (extract(epoch from now()) * 1000)::bigint;
  v_qtd int;
begin
  v_loja := public.site_checa_token(p_token);
  select * into r from public.site_reservas where id = p_reserva for update;
  if not found then raise exception 'reserva nao encontrada'; end if;
  if r.status in ('pago', 'conflito') then return r.status; end if;
  if r.payment_id is not null and r.payment_id <> p_payment then raise exception 'pagamento de outra reserva'; end if;
  if p_valor < r.preco + coalesce(r.frete,0) then raise exception 'valor menor que o preco'; end if;

  perform pg_advisory_xact_lock(hashtext('site-reserva-' || r.codigo));
  -- uma peça disponível com esse código (a de maior quantidade primeiro)
  select d.id, d.data into v_peca from public.docs d
  where d.loja_id = v_loja and d.col = 'pecas'
    and coalesce(d.data->>'status','disponivel') = 'disponivel'
    and coalesce((d.data->>'qtd')::numeric,0) > 0
    and public.site_cod(d.data->>'codigo') = r.codigo
  order by (d.data->>'qtd')::numeric desc limit 1
  for update;

  if not found then
    -- pagou depois que a reserva venceu e outra pessoa levou a peça: a Fabi devolve ou oferece outra
    update public.site_reservas set status = 'conflito', payment_id = p_payment, pago_em = now() where id = r.id;
    return 'conflito';
  end if;

  v_qtd := greatest(coalesce((v_peca.data->>'qtd')::numeric,0)::int - 1, 0);
  update public.docs set data = data || jsonb_build_object('qtd', v_qtd, 'status', case when v_qtd > 0 then 'disponivel' else 'vendido' end, 'vendidaEm', v_hoje),
         atualizado_em = now()
  where loja_id = v_loja and col = 'pecas' and id = v_peca.id;

  -- cliente: reaproveita pelo telefone, senão cria
  select d.id into v_cli from public.docs d
  where d.loja_id = v_loja and d.col = 'clientes' and r.tel <> ''
    and right(regexp_replace(coalesce(d.data->>'tel',''),'\D','','g'), 9) = right(r.tel, 9)
  limit 1;
  if v_cli is null then
    v_cli := replace(gen_random_uuid()::text, '-', '');
    insert into public.docs(loja_id, col, id, data) values (v_loja, 'clientes', v_cli,
      jsonb_build_object('nome', coalesce(nullif(r.nome,''),'Cliente do site'), 'tel', r.tel, 'email', r.email, 'obs', 'Compra pelo site' || coalesce('. Endereço: ' || (r.endereco->>'texto'), ''), 'ts', v_ts));
  elsif r.endereco is not null then
    -- cliente que já existia: guarda o endereço novo nas observações
    update public.docs set data = data || jsonb_build_object('obs', trim(both ' .' from coalesce(data->>'obs','')) ||
             case when coalesce(data->>'obs','') = '' then '' else '. ' end || 'Endereço (site): ' || (r.endereco->>'texto')),
           atualizado_em = now()
    where loja_id = v_loja and col = 'clientes' and id = v_cli
      and position(r.endereco->>'texto' in coalesce(data->>'obs','')) = 0;
  end if;

  v_venda := replace(gen_random_uuid()::text, '-', '');
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'vendas', v_venda, jsonb_build_object(
    'clienteId', v_cli, 'data', v_hoje,
    'itens', jsonb_build_array(jsonb_build_object('pecaId', v_peca.id, 'codigo', v_peca.data->>'codigo',
       'nome', coalesce(v_peca.data->>'nome', r.peca_nome) || coalesce(' (' || r.banho || ')', ''), 'tabela', r.preco, 'cobrado', r.preco)),
    'total', r.preco, 'desconto', 0, 'forma', 'Pix', 'parcelas', 1, 'origem', 'site', 'pagamentoMP', p_payment,
    'entrega', coalesce(r.entrega_rotulo, 'Combinar com a cliente'), 'frete', coalesce(r.frete,0),
    'endereco', r.endereco->>'texto', 'ts', v_ts));

  v_rec := replace(gen_random_uuid()::text, '-', '');
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'recebimentos', v_rec, jsonb_build_object(
    'clienteId', v_cli, 'vendaId', v_venda, 'venc', v_hoje, 'valor', r.preco, 'pago', true, 'pagoEm', v_hoje,
    'forma', 'Pix', 'desc', 'parcela 1/1', 'ts', v_ts));
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'movimentos', replace(gen_random_uuid()::text, '-', ''), jsonb_build_object(
    'tipo', 'entrada', 'data', v_hoje, 'valor', r.preco,
    'desc', 'Venda ' || coalesce(nullif(r.nome,''),'cliente do site') || ' (Pix pelo site)', 'recebId', v_rec, 'ts', v_ts));

  -- frete pago pela cliente: entra no caixa separado da venda (a Fabi lança a saída quando pagar a postagem)
  if coalesce(r.frete,0) > 0 then
    insert into public.docs(loja_id, col, id, data) values (v_loja, 'movimentos', replace(gen_random_uuid()::text, '-', ''), jsonb_build_object(
      'tipo', 'entrada', 'data', v_hoje, 'valor', r.frete,
      'desc', 'Frete pago pela cliente: ' || r.entrega_rotulo || ' (' || coalesce(nullif(r.nome,''),'cliente do site') || ', pedido ' || upper(left(r.id::text, 8)) || ')' ||
              coalesce('. ' || (r.endereco->>'texto'), ''),
      'ts', v_ts + 1));
  end if;

  update public.site_reservas set status = 'pago', payment_id = p_payment, pago_em = now(), venda_id = v_venda where id = r.id;
  return 'pago';
end $$;
