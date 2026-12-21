-- Site: aceita códigos com tamanho (P, M, G) no fim, como 110886-P, 110886-M, 110886-G.
-- Antes, o "-P" era jogado fora e as três peças viravam o mesmo código 110886.
-- Agora o código do site fica 110886P, 110886M, 110886G. Os códigos só com números não mudam.
-- Pode rodar de novo sem problema.
create or replace function public.site_cod(t text) returns text
language sql immutable as $$
  select regexp_replace(coalesce(t,''), '\D', '', 'g')
      || coalesce(upper(substring(coalesce(t,'') from '\d[\s-]*([PpMmGg])\s*$')), '')
$$;
