-- =============================================
-- 03-limpeza.sql  (SUGESTÃO: ainda não está em produção)
-- Apaga travas vencidas há mais de 1 dia.
-- A tabela é pequena, mas cada texto diferente vira uma linha nova,
-- então ela cresce devagar com o tempo.
-- =============================================

delete from public.bot_envio_trava
 where ate < now() - interval '1 day';

-- Para rodar todo dia às 4h com a extensão pg_cron do Supabase:
-- select cron.schedule('limpa-bot-envio-trava', '0 4 * * *',
--   $$ delete from public.bot_envio_trava where ate < now() - interval '1 day' $$);
