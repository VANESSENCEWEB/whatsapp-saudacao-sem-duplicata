-- =============================================
-- 01-tabela.sql
-- Cria a "trava de envio": guarda, por conversa,
-- qual resposta acabou de ser enviada e até quando
-- ela não pode ser repetida.
-- =============================================

create table if not exists public.bot_envio_trava (
  conversation_id bigint      not null,  -- de qual conversa é a resposta
  chave           text        not null,  -- "nome" da resposta (ex.: 'abertura', 'consulta:ABC123')
  ate             timestamptz not null,  -- até quando essa resposta fica bloqueada
  primary key (conversation_id, chave)   -- só pode existir UMA linha por conversa + chave
);

-- Segurança: liga o RLS (Row Level Security).
-- Sem nenhuma política criada, ninguém consegue ler ou escrever
-- usando a chave pública do Supabase. Só o servidor (n8n) acessa.
alter table public.bot_envio_trava enable row level security;
