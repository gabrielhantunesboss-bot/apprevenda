-- Painel do site: contagem de visitas e acesso só do administrador (21/12/2026)
-- Rodar UMA vez no Supabase > SQL Editor, trocando o e-mail no fim do arquivo.
-- Pode rodar de novo sem problema. Não muda nada em estoque, vendas ou Pix.

-- Quem pode ver o painel. Sem nenhuma política, ninguém lê nem grava pelo app: só por aqui, no SQL Editor.
create table if not exists public.site_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.site_admins enable row level security;
revoke all on public.site_admins from anon, authenticated;

-- Contagens anônimas: "visita" é um número sorteado que some quando a pessoa fecha a aba
create table if not exists public.site_eventos (
  id bigint generated always as identity primary key,
  em timestamptz not null default now(),
  tipo text not null check (tipo in ('visita','peca','whats','comprar')),
  visita uuid not null,
  peca text,
  codigo text,
  origem text not null default 'direto',
  aparelho text not null default 'celular'
);
create index if not exists site_eventos_em on public.site_eventos (em);
create index if not exists site_eventos_visita on public.site_eventos (visita);
alter table public.site_eventos enable row level security;
revoke all on public.site_eventos from anon, authenticated;

-- O frete já existe se o site-frete.sql foi rodado; isto só garante
alter table public.site_reservas add column if not exists frete numeric(10,2) not null default 0;

-- Grava uma contagem (só o servidor do site chama, com a senha dele)
create or replace function public.site_medir(p_token text, p_tipo text, p_visita uuid, p_peca text, p_codigo text, p_origem text, p_aparelho text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.site_checa_token(p_token);
  -- freios contra abuso: 200 toques por visita e 20 mil por dia
  if (select count(*) from public.site_eventos where visita = p_visita) >= 200 then return; end if;
  if (select count(*) from public.site_eventos where em > now() - interval '1 day') >= 20000 then return; end if;
  insert into public.site_eventos(tipo, visita, peca, codigo, origem, aparelho)
  values (p_tipo, p_visita, left(p_peca, 80), left(p_codigo, 20), left(p_origem, 20), left(p_aparelho, 20));
  -- faxina: guarda pouco mais de um ano
  if random() < 0.01 then delete from public.site_eventos where em < now() - interval '400 days'; end if;
end $$;

-- Diz ao app se quem está logado é o administrador (devolve a loja do site) ou não (devolve vazio)
create or replace function public.site_admin_loja() returns uuid
language sql stable security definer set search_path = public as $$
  select c.loja_id from public.site_config c
  where c.id = 1
    and exists (select 1 from public.site_admins a where a.user_id = auth.uid())
    and exists (select 1 from public.membros m where m.user_id = auth.uid() and m.loja_id = c.loja_id)
$$;

-- Os números do painel. Quem não é administrador recebe erro, mesmo sendo da loja.
create or replace function public.site_painel(p_dias int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  tz constant text := 'America/Sao_Paulo';
  v_dias int := least(greatest(coalesce(p_dias, 7), 1), 365);
  v_hoje date := (now() at time zone tz)::date;
  v_ini timestamptz; v_ini0 timestamptz; v_fim0 timestamptz; v_desde timestamptz;
begin
  if public.site_admin_loja() is null then raise exception 'acesso negado'; end if;
  v_ini  := (v_hoje - (v_dias - 1))::timestamp at time zone tz;
  -- período anterior do mesmo tamanho, até a mesma hora do dia, para a comparação ser justa
  v_ini0 := v_ini - make_interval(days => v_dias);
  v_fim0 := now() - make_interval(days => v_dias);
  select min(em) into v_desde from public.site_eventos;
  return jsonb_build_object(
    'desde', v_desde,
    'ini', v_hoje - (v_dias - 1),
    'fim', v_hoje,
    'compara', coalesce(v_desde <= v_ini0, false),
    'agora', public.site_resumo(v_ini, now(), v_desde),
    'antes', public.site_resumo(v_ini0, v_fim0, v_desde),
    'dias', (select jsonb_agg(jsonb_build_object('d', g.d::date, 'v', coalesce(x.n, 0)) order by g.d)
             from generate_series((v_hoje - (v_dias - 1))::timestamp, v_hoje::timestamp, interval '1 day') g(d)
             left join (select (em at time zone tz)::date as d, count(distinct visita) as n from public.site_eventos where em >= v_ini group by 1) x on x.d = g.d::date),
    'origens', (select coalesce(jsonb_object_agg(origem, n), '{}') from (select origem, count(distinct visita) n from public.site_eventos where em >= v_ini group by 1) o),
    'aparelhos', (select coalesce(jsonb_object_agg(aparelho, n), '{}') from (select aparelho, count(distinct visita) n from public.site_eventos where em >= v_ini group by 1) a),
    'pecas', (select coalesce(jsonb_agg(to_jsonb(p) order by p.vistas desc, p.whats + p.comprar desc, p.peca), '[]') from (
        select peca, max(codigo) as codigo,
               count(distinct visita) filter (where tipo = 'peca') as vistas,
               count(distinct visita) filter (where tipo = 'whats') as whats,
               count(distinct visita) filter (where tipo = 'comprar') as comprar
        from public.site_eventos where em >= v_ini and peca is not null group by peca
        order by 3 desc, 4 desc limit 200) p),
    'pix', (select coalesce(jsonb_agg(to_jsonb(r) order by r.em desc), '[]') from (
        select s.criado_em as em, upper(left(s.id::text, 8)) as pedido, s.peca_nome as peca, s.banho, s.preco + s.frete as valor,
               case when s.status = 'pendente' and s.expira_em < now() then 'expirado' else s.status end as status
        from public.site_reservas s where s.criado_em >= v_ini and s.payment_id is not null
        order by s.criado_em desc limit 30) r)
  );
end $$;

-- Totais de um intervalo. O funil de Pix só conta desde que as visitas começaram a ser medidas.
create or replace function public.site_resumo(p_ini timestamptz, p_fim timestamptz, p_desde timestamptz) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'visitas', count(distinct visita),
    'viram', count(distinct visita) filter (where tipo = 'peca'),
    'whats', count(distinct visita) filter (where tipo = 'whats'),
    'comprar', count(distinct visita) filter (where tipo = 'comprar'),
    'interesse', count(distinct visita) filter (where tipo in ('whats', 'comprar')))
    || (select jsonb_build_object(
          'pix', count(*),
          'pagos', count(*) filter (where status in ('pago', 'conflito')),
          'conflitos', count(*) filter (where status = 'conflito'),
          'vendido', coalesce(sum(preco) filter (where status = 'pago'), 0),
          'pagosMedidos', count(*) filter (where status in ('pago', 'conflito') and criado_em >= p_desde))
        from public.site_reservas
        where criado_em >= p_ini and criado_em < p_fim and payment_id is not null)
  from public.site_eventos where em >= p_ini and em < p_fim
$$;

-- O Supabase libera toda função nova para todo mundo: aqui fechamos uma por uma
revoke all on function public.site_resumo(timestamptz, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.site_admin_loja() from public, anon;
revoke all on function public.site_painel(int) from public, anon;
grant execute on function public.site_admin_loja() to authenticated;
grant execute on function public.site_painel(int) to authenticated;
grant execute on function public.site_medir(text, text, uuid, text, text, text, text) to anon;

-- ============ QUEM VÊ O PAINEL ============
-- Troque pelo e-mail que você usa para entrar no app Vitrine. Só essa conta fica com acesso.
do $$
declare
  v_email text := 'SEU-EMAIL-DO-APP';
  v_id uuid; v_contas text;
begin
  select u.id into v_id from auth.users u
    join public.membros m on m.user_id = u.id
    join public.site_config c on c.loja_id = m.loja_id and c.id = 1
  where lower(u.email) = lower(trim(v_email));
  if v_id is null then
    select string_agg(u.email, ', ') into v_contas from auth.users u
      join public.membros m on m.user_id = u.id join public.site_config c on c.loja_id = m.loja_id and c.id = 1;
    raise exception 'O e-mail % não é de uma conta da loja. Contas da loja: %. Troque o e-mail no fim do arquivo e rode tudo de novo.', v_email, coalesce(v_contas, 'nenhuma');
  end if;
  delete from public.site_admins where user_id <> v_id;
  insert into public.site_admins(user_id) values (v_id) on conflict do nothing;
end $$;

-- Confere: deve aparecer uma linha só, com o seu e-mail
select u.email as "só esta conta vê o painel" from public.site_admins a join auth.users u on u.id = a.user_id;
