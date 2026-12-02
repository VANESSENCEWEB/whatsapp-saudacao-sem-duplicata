# Primeira ideia: buffer com espera

Antes da solução que está em produção (a [chave de envio](../README.md#a-solução)), testei outra abordagem: um **buffer**, ou "sala de espera" das mensagens.

## Como funcionava

```text
Mensagem chega → Grava no buffer → Espera 30s → Sou a última?
                                                   ├─ sim → Responde uma vez, com todas as mensagens juntas
                                                   └─ não → Fica quieta
```

1. Cada mensagem vira uma linha na tabela `message_buffer` com um `id` crescente ([`01-tabela-buffer.sql`](01-tabela-buffer.sql)).
2. O fluxo espera 30 segundos para o hóspede terminar de escrever.
3. Um único `UPDATE` atômico verifica se existe mensagem mais nova na conversa e, ao mesmo tempo, marca as pendentes como respondidas ([`02-sou-a-ultima.sql`](02-sou-a-ultima.sql)). Só a execução da última mensagem consegue marcar e responde.

O fluxo de teste do n8n está em [`fluxo-buffer.json`](fluxo-buffer.json).

## Por que não foi para produção

Funcionou no fluxo de teste, mas, comparando com a chave de envio:

| | Buffer | Chave de envio |
|---|---|---|
| Tempo de resposta | Toda resposta atrasa 30 s | Responde na hora |
| Se a execução falhar | Se a execução da última mensagem cair, as anteriores já desistiram e o hóspede fica sem resposta | Se o banco falhar, o bot responde mesmo assim |
| Mudança no fluxo | Nós novos logo na entrada, antes de toda a lógica | Uma checagem só no fim, antes de enviar |
| Junta várias mensagens numa resposta | Sim | Não |

O buffer continua sendo uma boa opção quando o mais importante é **juntar** o que o hóspede escreveu em uma resposta só, por exemplo para mandar tudo de uma vez para uma IA.
