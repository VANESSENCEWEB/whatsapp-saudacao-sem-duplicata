-- =============================================
-- 02-ganhou-envio.sql
-- Função chamada pelo n8n logo ANTES de enviar uma resposta.
-- Pergunta: "posso mandar esta resposta nesta conversa?"
--
-- Parâmetros:
--   p_conversa = conversation_id
--   p_chave    = nome da resposta (montado no nó "Chave de envio")
--   p_segundos = por quanto tempo bloquear repetições (padrão: 20)
--
-- Retorna:
--   true  -> ganhei: sou a primeira, pode enviar
--   false -> perdi: outra execução já enviou essa mesma resposta há pouco
-- =============================================

create or replace function public.fn_bot_ganhou_envio(
  p_conversa bigint,
  p_chave    text,
  p_segundos integer default 20
)
returns boolean
language plpgsql
set search_path to ''          -- segurança: a função não depende do search_path de quem chama
as $function$
begin
  -- Tenta gravar a trava. Três situações possíveis:
  insert into public.bot_envio_trava as t (conversation_id, chave, ate)
  values (p_conversa, p_chave, clock_timestamp() + make_interval(secs => p_segundos))
  on conflict (conversation_id, chave) do update
     set ate = excluded.ate
   -- ...só renova se a trava anterior JÁ VENCEU.
   where t.ate <= clock_timestamp();

  -- 1) Não existia trava         -> INSERT acontece      -> found = true
  -- 2) Existia e já venceu        -> UPDATE acontece      -> found = true
  -- 3) Existia e ainda está ativa -> nada acontece        -> found = false
  return found;
end
$function$;

-- Por que isso é seguro?
-- O INSERT ... ON CONFLICT é um comando único (atômico) e a chave primária
-- (conversation_id, chave) impede duas linhas iguais. Se várias execuções
-- chamarem a função no mesmo instante, o banco faz uma esperar a outra:
-- só a primeira recebe true. As demais recebem false.
