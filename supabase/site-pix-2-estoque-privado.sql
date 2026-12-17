-- Atualização (17/12/2026): o estoque só sai com a senha do site.
-- Rodar uma vez no SQL Editor. Depois disso, ninguém consegue listar o estoque da loja direto no banco.
drop function if exists public.site_estoque();
create or replace function public.site_estoque(p_token text)
returns table(codigo text, preco numeric, disponivel int, reservado int)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare v_loja uuid;
begin
  v_loja := public.site_checa_token(p_token);
  perform public.site_expira();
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
