
# Saudação sem duplicata no WhatsApp

Como resolvi o problema do chatbot de WhatsApp da Recife Flats Temporada, que mandava a mesma saudação várias vezes quando o hóspede escrevia rápido.

> Em construção: a documentação está sendo publicada aos poucos.





## O problema

Na Recife Flats Temporada, empresa de hospedagem por temporada em Recife, o chatbot de atendimento no WhatsApp (feito com n8n e Chatwoot) mandava uma mensagem de boas-vindas para cada hóspede novo.

Só que hóspede escreve assim:

> Oi
> tudo bem?
> cheguei

Três mensagens em poucos segundos. E o chatbot respondia **três vezes** a mesma saudação.

### Por que acontecia

Cada mensagem que chega dispara uma **execução separada** do fluxo no n8n. As três execuções rodam ao mesmo tempo, e todas perguntam: "já mandei boas-vindas para essa pessoa?". Como nenhuma terminou ainda, as três ouvem "não", e as três respondem.

É como três atendentes ouvindo o mesmo telefone tocar e atendendo juntos, porque nenhum viu o outro levantar.

O nome técnico disso é **condição de corrida** (*race condition*): o resultado depende de quem termina primeiro, e ninguém está coordenando.

## A solução

Em vez de responder na hora, o chatbot agora coloca cada mensagem numa **sala de espera** (um *buffer*) e aguarda alguns segundos para ver se o hóspede ainda vai escrever mais.

Depois da espera, cada execução faz uma única pergunta ao banco: **"a minha mensagem é a mais recente desta conversa?"**

- Se **não** for, ela fica quieta: outra mensagem chegou depois e vai cuidar da resposta.
- Se **for**, ela responde **uma vez só**, já com todas as mensagens juntas.

Voltando aos atendentes: agora existe uma regra clara de que só atende quem ouviu o último toque.

## Como funciona

```text
Mensagem chega → Grava no buffer → Espera 30s → Sou a última?
                                                   ├─ sim → Responde uma vez
                                                   └─ não → Fica quieta
```

1. **Grava no buffer:** cada mensagem vira uma linha na tabela `message_buffer` e recebe um `id` crescente, ou seja, quem chegou depois tem `id` maior. Veja [`sql/01-tabela.sql`](sql/01-tabela.sql).
2. **Espera 30s:** o fluxo do n8n pausa e dá tempo para o hóspede terminar de escrever.
3. **Sou a última?:** uma consulta verifica se existe mensagem mais nova na mesma conversa e, ao mesmo tempo, marca as pendentes como respondidas. Veja [`sql/02-sou-a-ultima.sql`](sql/02-sou-a-ultima.sql).
4. **Responde ou ignora:** um nó IF olha o resultado. Se `total > 0`, responde; se `total = 0`, encerra sem fazer nada.

Os diagramas de antes e depois estão em [`docs/fluxo.md`](docs/fluxo.md), e o fluxo pronto para importar no n8n está em [`n8n/fluxo-exemplo.json`](n8n/fluxo-exemplo.json).
