-- Fabi Semijoias: Pix no site com reserva de 15 minutos
-- Rodar uma vez no Supabase > SQL Editor, depois do schema.sql do app Vitrine.
-- O site lê o estoque do app (docs, col 'pecas') e, quando o Mercado Pago
-- confirma o pagamento, registra a venda no app e baixa a peça.

create extension if not exists pgcrypto with schema extensions;

-- Configuração: qual loja do app abastece o site e o hash da senha do servidor
create table if not exists public.site_config (
  id int primary key default 1 check (id = 1),
  loja_id uuid not null references public.lojas(id) on delete cascade,
  token_hash text,
  minutos int not null default 15
);

-- Reservas feitas pelo site (uma por tentativa de compra)
create table if not exists public.site_reservas (
  id uuid primary key default gen_random_uuid(),
  codigo text not null,
  peca_nome text,
  banho text,
  preco numeric(10,2) not null,
  nome text,
  tel text,
  email text,
  payment_id text,
  status text not null default 'pendente' check (status in ('pendente','pago','expirado','conflito')),
  criado_em timestamptz not null default now(),
  expira_em timestamptz not null,
  pago_em timestamptz,
  venda_id text
);
create index if not exists site_reservas_cod on public.site_reservas (codigo, status, expira_em);

-- Ninguém lê ou grava essas tabelas direto: só pelas funções abaixo
alter table public.site_config enable row level security;
alter table public.site_reservas enable row level security;

-- Membros da loja veem as reservas do site (para conferir no app, se quiser)
drop policy if exists site_reservas_ler on public.site_reservas;
create policy site_reservas_ler on public.site_reservas for select
  using (exists (select 1 from public.site_config c where c.loja_id in (select public.minhas_lojas())));

create or replace function public.site_cod(t text) returns text
language sql immutable as $$ select regexp_replace(coalesce(t,''), '\D', '', 'g') $$;

create or replace function public.site_checa_token(p_token text) returns uuid
language plpgsql stable security definer set search_path = public, extensions as $$
declare c public.site_config;
begin
  select * into c from public.site_config where id = 1;
  if not found or c.token_hash is null
     or encode(extensions.digest(coalesce(p_token,''), 'sha256'), 'hex') <> c.token_hash then
    raise exception 'acesso negado';
  end if;
  return c.loja_id;
end $$;

-- Libera reservas vencidas (chamado por todas as funções; não precisa de agendador)
create or replace function public.site_expira() returns void
language sql security definer set search_path = public as $$
  update public.site_reservas set status = 'expirado'
  where status = 'pendente' and expira_em < now() - interval '2 minutes'
$$;

-- Estoque público do site: código, preço e quantas peças podem ser compradas agora
create or replace function public.site_estoque()
returns table(codigo text, preco numeric, disponivel int, reservado int)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare v_loja uuid;
begin
  perform public.site_expira();
  select loja_id into v_loja from public.site_config where id = 1;
  return query
  with p as (
    select public.site_cod(d.data->>'codigo') as cod,
           case when coalesce(d.data->>'status', 'disponivel') = 'disponivel'
                then greatest(coalesce((d.data->>'qtd')::numeric, 0), 0)::int else 0 end as qtd,
           nullif(d.data->>'preco', '')::numeric as preco
    from public.docs d
    where d.loja_id = v_loja and d.col = 'pecas'
  ), g as (
    -- inclui as esgotadas (qtd 0); código que não existe no app fica de fora e o site usa só o WhatsApp
    select cod, sum(qtd)::int as qtd, max(preco) as preco from p where cod <> '' group by cod
  ), r as (
    select public.site_cod(s.codigo) as cod, count(*)::int as n from public.site_reservas s
    where s.status = 'pendente' and s.expira_em > now() group by 1
  )
  select g.cod, g.preco, greatest(g.qtd - coalesce(r.n, 0), 0), coalesce(r.n, 0)
  from g left join r using (cod);
end $$;

-- Reserva uma peça por X minutos (só o servidor do site chama, com a senha)
create or replace function public.site_reservar(p_token text, p_codigo text, p_nome text, p_tel text, p_email text, p_peca text, p_banho text)
returns table(reserva uuid, preco numeric, expira_em timestamptz)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare v_loja uuid; v_cod text := public.site_cod(p_codigo); v_qtd int; v_preco numeric; v_res int; v_min int; v_id uuid; v_exp timestamptz;
begin
  v_loja := public.site_checa_token(p_token);
  perform public.site_expira();
  -- trava por código para duas pessoas não reservarem a última peça ao mesmo tempo
  perform pg_advisory_xact_lock(hashtext('site-reserva-' || v_cod));
  select coalesce(sum(greatest(coalesce((d.data->>'qtd')::numeric,0),0)),0)::int, max(nullif(d.data->>'preco','')::numeric)
    into v_qtd, v_preco
  from public.docs d
  where d.loja_id = v_loja and d.col = 'pecas'
    and coalesce(d.data->>'status','disponivel') = 'disponivel'
    and public.site_cod(d.data->>'codigo') = v_cod;
  select count(*) into v_res from public.site_reservas s
  where public.site_cod(s.codigo) = v_cod and s.status = 'pendente' and s.expira_em > now();
  if v_cod = '' or coalesce(v_qtd,0) - v_res <= 0 then raise exception 'indisponivel'; end if;
  if v_preco is null or v_preco <= 0 then raise exception 'sem preco'; end if;
  select minutos into v_min from public.site_config where id = 1;
  v_exp := now() + make_interval(mins => v_min);
  insert into public.site_reservas(codigo, peca_nome, banho, preco, nome, tel, email, expira_em)
  values (v_cod, left(p_peca,120), left(p_banho,40), v_preco, left(trim(p_nome),120), left(regexp_replace(coalesce(p_tel,''),'\D','','g'),20), left(lower(trim(p_email)),160), v_exp)
  returning id into v_id;
  return query select v_id, v_preco, v_exp;
end $$;

create or replace function public.site_vincular(p_token text, p_reserva uuid, p_payment text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.site_checa_token(p_token);
  update public.site_reservas set payment_id = p_payment where id = p_reserva and payment_id is null;
end $$;

-- Desfaz uma reserva que não chegou a gerar Pix (erro no Mercado Pago)
create or replace function public.site_cancelar(p_token text, p_reserva uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.site_checa_token(p_token);
  update public.site_reservas set status = 'expirado' where id = p_reserva and status = 'pendente' and payment_id is null;
end $$;

-- Dados da reserva para o servidor conferir no Mercado Pago
create or replace function public.site_reserva_info(p_token text, p_reserva uuid)
returns table(status text, payment_id text, preco numeric, expira_em timestamptz)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.site_checa_token(p_token);
  perform public.site_expira();
  return query select s.status, s.payment_id, s.preco, s.expira_em from public.site_reservas s where s.id = p_reserva;
end $$;

-- Pagamento aprovado: registra a venda no app e baixa a peça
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
  if p_valor < r.preco then raise exception 'valor menor que o preco'; end if;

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
      jsonb_build_object('nome', coalesce(nullif(r.nome,''),'Cliente do site'), 'tel', r.tel, 'email', r.email, 'obs', 'Compra pelo site', 'ts', v_ts));
  end if;

  v_venda := replace(gen_random_uuid()::text, '-', '');
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'vendas', v_venda, jsonb_build_object(
    'clienteId', v_cli, 'data', v_hoje,
    'itens', jsonb_build_array(jsonb_build_object('pecaId', v_peca.id, 'codigo', v_peca.data->>'codigo',
       'nome', coalesce(v_peca.data->>'nome', r.peca_nome) || coalesce(' (' || r.banho || ')', ''), 'tabela', r.preco, 'cobrado', r.preco)),
    'total', r.preco, 'desconto', 0, 'forma', 'Pix', 'parcelas', 1, 'origem', 'site', 'pagamentoMP', p_payment, 'ts', v_ts));

  v_rec := replace(gen_random_uuid()::text, '-', '');
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'recebimentos', v_rec, jsonb_build_object(
    'clienteId', v_cli, 'vendaId', v_venda, 'venc', v_hoje, 'valor', r.preco, 'pago', true, 'pagoEm', v_hoje,
    'forma', 'Pix', 'desc', 'parcela 1/1', 'ts', v_ts));
  insert into public.docs(loja_id, col, id, data) values (v_loja, 'movimentos', replace(gen_random_uuid()::text, '-', ''), jsonb_build_object(
    'tipo', 'entrada', 'data', v_hoje, 'valor', r.preco,
    'desc', 'Venda ' || coalesce(nullif(r.nome,''),'cliente do site') || ' (Pix pelo site)', 'recebId', v_rec, 'ts', v_ts));

  update public.site_reservas set status = 'pago', payment_id = p_payment, pago_em = now(), venda_id = v_venda where id = r.id;
  return 'pago';
end $$;

-- Status público de uma reserva (o id é aleatório; não expõe dados da cliente)
create or replace function public.site_status(p_reserva uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when s.status = 'pendente' and s.expira_em < now() then 'expirado' else s.status end
  from public.site_reservas s where s.id = p_reserva
$$;

revoke all on function public.site_checa_token(text) from public, anon, authenticated;
revoke all on function public.site_expira() from public, anon, authenticated;
grant execute on function public.site_estoque() to anon, authenticated;
grant execute on function public.site_status(uuid) to anon, authenticated;

-- ============ CONFIGURAÇÃO (troque os dois valores e rode) ============
-- 1) Confira o id da sua loja:   select id, nome from public.lojas;
-- 2) Troque SUA_SENHA_DO_SITE pela mesma senha que você colocar na Vercel em SITE_TOKEN.
-- insert into public.site_config (id, loja_id, token_hash)
-- values (1, 'ID-DA-LOJA', encode(extensions.digest('SUA_SENHA_DO_SITE', 'sha256'), 'hex'))
-- on conflict (id) do update set loja_id = excluded.loja_id, token_hash = excluded.token_hash;
