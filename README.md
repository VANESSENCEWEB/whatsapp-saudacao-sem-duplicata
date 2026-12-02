
# Saudação sem duplicata no WhatsApp

Como resolvi o problema do chatbot de WhatsApp da Recife Flats Temporada, que mandava a mesma saudação várias vezes quando o hóspede escrevia rápido.

![Antes: três saudações iguais. Depois: só a primeira execução ganha o envio e responde](docs/assets/saudacao-chave-envio.gif)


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

Antes de enviar qualquer resposta, cada execução faz uma pergunta ao banco de dados: **"posso mandar esta resposta nesta conversa?"**

- A **primeira** execução ouve "sim", envia e deixa uma **trava** de 20 segundos para aquela resposta.
- As outras, que chegam logo depois querendo mandar a mesma coisa, ouvem "não" e ficam quietas.

Voltando aos atendentes: agora existe um **livro de registro** ao lado do telefone. Quem vai atender escreve o nome primeiro, e quem chega depois vê o nome escrito e volta para o lugar.

Essa solução está **em produção** no chatbot da Recife Flats Temporada.

## Como funciona

```text
Mensagem chega → Chatbot monta a resposta → Chave de envio → Ganhou o envio?
                                                               ├─ sim → Responde
                                                               ├─ não → Fica quieta
                                                               └─ banco falhou → Responde mesmo assim
```

1. **Chatbot monta a resposta:** a lógica normal decide o que responder (no projeto real, o nó *Motor de Estado*).
2. **Chave de envio:** dá um "nome" para a resposta. A saudação vira `abertura`, uma consulta de reserva vira `consulta:<código>`, e qualquer outro texto vira `texto:<conteúdo>`. Duas execuções com a mesma chave na mesma conversa estão tentando mandar a **mesma** resposta.
3. **Ganhou o envio?:** chama a função `fn_bot_ganhou_envio(conversa, chave, 20)` no banco. Ela tenta gravar uma linha na tabela `bot_envio_trava` valendo por 20 segundos. Veja [`sql/01-tabela.sql`](sql/01-tabela.sql) e [`sql/02-ganhou-envio.sql`](sql/02-ganhou-envio.sql).
4. **Decide envio:** se a função respondeu `false`, a execução termina sem enviar. Caso contrário, a resposta segue para o WhatsApp.

Os diagramas estão em [`docs/fluxo.md`](docs/fluxo.md), e o fluxo pronto para importar no n8n está em [`n8n/fluxo-exemplo.json`](n8n/fluxo-exemplo.json).

## Por que é seguro

O ponto delicado é o mesmo do problema original: várias execuções podem chegar à pergunta **no mesmo instante**.

Por isso a função usa **um único comando** `INSERT ... ON CONFLICT`, que é atômico. A tabela tem chave primária em `(conversation_id, chave)`, então não podem existir duas linhas iguais. Se duas execuções tentarem gravar juntas, o banco (Postgres) faz uma esperar a outra: a primeira grava e recebe `true`, e a segunda encontra a trava ativa e recebe `false`.

Se fosse feito em dois passos (primeiro *consultar* se existe trava, depois *gravar*), as execuções poderiam consultar ao mesmo tempo, todas ouviriam "não tem trava", e a duplicata voltaria.

Além disso:

- **Nunca deixa o hóspede sem resposta:** se o banco falhar ou não conectar em 2 segundos, o nó segue em frente e o bot responde. Uma saudação repetida de vez em quando é melhor que silêncio.
- **A trava vence sozinha:** depois de 20 segundos, a mesma resposta pode ser enviada de novo, por exemplo se o hóspede pedir o menu outra vez.
- A tabela tem **RLS** (Row Level Security) ligado e nenhuma política pública: só o servidor (n8n) acessa.
- A função usa `set search_path to ''`, então não pode ser enganada por tabelas com o mesmo nome em outro esquema.
- O fluxo de exemplo **não traz credenciais**, e os valores entram na consulta como **parâmetros** (`$1`, `$2`), o que evita *SQL injection*.

No projeto real existe ainda uma segunda camada, dentro do *Motor de Estado*: uma trava em memória que faz a segunda execução de uma conversa esperar a primeira gravar o estado antes de ler.

## Como testar

Você vai precisar de um banco Postgres (eu usei o [Supabase](https://supabase.com)) e de um [n8n](https://n8n.io).

1. **Crie a tabela e a função:** rode [`sql/01-tabela.sql`](sql/01-tabela.sql) e depois [`sql/02-ganhou-envio.sql`](sql/02-ganhou-envio.sql) no editor SQL do banco.
2. **Importe o fluxo:** no n8n, use *Import from File* e escolha [`n8n/fluxo-exemplo.json`](n8n/fluxo-exemplo.json).
3. **Conecte o banco:** no nó **Ganhou o envio?**, selecione a sua credencial Postgres.
4. **Ative o fluxo** e mande três mensagens seguidas para o webhook, simulando o hóspede:

```bash
URL="https://SEU-N8N/webhook/teste-chave-envio"

curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "Oi"}' &
curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "tudo bem?"}' &
curl -X POST "$URL" -H "Content-Type: application/json" -d '{"conversation_id": 999001, "content": "cheguei"}' &
wait
```

5. **Confira as execuções:** só uma chega em **Responde (simulado)**. Nas outras duas, **Ganhou o envio?** devolve `ganhou: false` e o fluxo para em **Decide envio**.

Também dá para testar só a função, direto no editor SQL:

```sql
select public.fn_bot_ganhou_envio(999001, 'abertura', 20);  -- true: ganhou
select public.fn_bot_ganhou_envio(999001, 'abertura', 20);  -- false: trava ativa
-- espere 20 segundos e rode de novo: true outra vez
```

> O nó de resposta é simulado de propósito. Em produção, ele é trocado pelo envio real da mensagem (no meu caso, pelo Chatwoot).

## Primeira ideia: buffer

Antes dessa solução, testei um **buffer**: cada mensagem esperava 30 segundos numa "sala de espera" e só a última respondia, juntando tudo. Funcionou em teste, mas atrasava toda resposta e deixava o hóspede sem resposta se a última execução falhasse. O código e a comparação estão em [`primeira-ideia-buffer/`](primeira-ideia-buffer/).

## Limitações e próximos passos

- **Não junta mensagens:** se o hóspede manda "Oi" e "cheguei", o bot responde à saudação uma vez só, mas não trata as duas mensagens como uma coisa só. Para isso, o buffer é melhor.
- **A tabela cresce devagar:** cada texto diferente vira uma linha nova e nada apaga as travas vencidas. Deixei uma sugestão de limpeza diária em [`sql/03-limpeza.sql`](sql/03-limpeza.sql).
- **20 segundos é uma escolha:** pouco tempo deixa passar repetições lentas, e muito tempo pode barrar uma resposta que o hóspede pediu de novo de propósito.

## O que aprendi

- Um bug que só aparece quando as coisas acontecem **ao mesmo tempo** não se resolve com mais um `IF`: é preciso um ponto único que decida por todos, e o banco de dados é bom nisso.
- **Consultar e depois agir** em dois passos abre espaço para condição de corrida. Juntar tudo num comando atômico fecha essa porta.
- A primeira solução que funciona nem sempre é a que vai para produção. Comparar o buffer com a chave de envio, pensando em tempo de resposta e no que acontece quando algo falha, mudou a escolha.
- Explicar o problema com uma analogia simples (os três atendentes) ajudou a mostrar o bug para quem não é da área antes de falar em código.
