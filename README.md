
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

## Por que é seguro

O ponto delicado é o mesmo do problema original: várias execuções podem chegar à pergunta "sou a última?" **no mesmo instante**.

Por isso a verificação e a marcação acontecem em **um único comando `UPDATE`**, que é atômico. O banco (Postgres) garante que, se duas execuções tentarem marcar as mesmas mensagens juntas, só uma consegue. A outra recebe `total = 0` e fica quieta.

Se fosse feito em dois passos (primeiro *consultar*, depois *marcar*), as execuções poderiam consultar ao mesmo tempo, todas ouviriam "pode responder", e a duplicata voltaria.

Além disso:

- A tabela tem **RLS** (Row Level Security) ligado e nenhuma política pública: só o servidor (n8n) acessa os dados.
- O fluxo de exemplo **não traz credenciais**: cada pessoa conecta o próprio banco ao importar.
- Os valores entram na consulta como **parâmetros** (`$1`, `$2`), nunca colados no texto do SQL, o que evita *SQL injection*.

## Como testar

Você vai precisar de um banco Postgres (eu usei o [Supabase](https://supabase.com)) e de um [n8n](https://n8n.io).

1. **Crie a tabela:** rode [`sql/01-tabela.sql`](sql/01-tabela.sql) no editor SQL do banco.
2. **Importe o fluxo:** no n8n, use *Import from File* e escolha [`n8n/fluxo-exemplo.json`](n8n/fluxo-exemplo.json).
3. **Conecte o banco:** nos nós **Grava no Buffer** e **Sou a última?**, selecione a sua credencial Postgres.
4. **Ative o fluxo** e mande três mensagens seguidas para o webhook, simulando o hóspede:

```bash
URL="https://SEU-N8N/webhook/teste-saudacao-buffer"

curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "Oi"}'
curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "tudo bem?"}'
curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "cheguei"}'
```

5. **Confira as execuções** depois de uns 30 segundos: as duas primeiras terminam em **Ignora (não é a última)** e só a terceira chega em **Responde (simulado)**, com uma saudação só e o campo `mensagens` valendo `Oi | tudo bem? | cheguei`.

> O nó de resposta é simulado de propósito. Em produção, ele é trocado pelo envio real da mensagem (no meu caso, pelo Chatwoot).

## Limitações e próximos passos

- **A tabela cresce com o tempo:** as mensagens marcadas como respondidas continuam guardadas. Vale criar uma limpeza periódica, por exemplo apagando o que tem mais de 7 dias.
- **Depende da última execução:** se a execução da última mensagem falhar (queda do n8n, erro de rede), as anteriores já desistiram e o hóspede fica sem resposta. Um próximo passo é ter uma rotina que procure mensagens pendentes antigas e responda.
- **30 segundos é uma escolha:** menos tempo responde mais rápido, mas aumenta a chance de cortar o hóspede no meio do raciocínio. Mais tempo junta melhor as mensagens, mas a resposta demora. O ideal é ajustar olhando conversas reais.

## O que aprendi

- Um bug que só aparece quando as coisas acontecem **ao mesmo tempo** não se resolve com mais um `IF`: é preciso um ponto único que decida por todos, e o banco de dados é bom nisso.
- **Consultar e depois agir** em dois passos abre espaço para condição de corrida. Juntar tudo num comando atômico fecha essa porta.
- Explicar o problema com uma analogia simples (os três atendentes) ajudou a mostrar o bug para quem não é da área antes de falar em código.
