# Fluxo: antes e depois

## Antes (com o problema)

Cada mensagem dispara uma execução. Todas perguntam "já saudei?" ao mesmo tempo, todas ouvem "não", e todas respondem.

```mermaid
sequenceDiagram
    participant H as Hóspede
    participant N as Chatbot (n8n)
    H->>N: "Oi"
    H->>N: "tudo bem?"
    H->>N: "cheguei"
    N-->>H: Saudação
    N-->>H: Saudação
    N-->>H: Saudação
```

## Depois (com a chave de envio)

Antes de enviar, cada execução pergunta ao banco se "ganhou o envio". Só a primeira com a mesma chave, dentro de 20 segundos, responde.

```mermaid
flowchart LR
    A[Mensagem chega] --> B[Chatbot monta a resposta]
    B --> C[Chave de envio<br/>ex.: 'abertura']
    C --> D{Ganhou o envio?<br/>banco, 20s}
    D -- sim --> E[Responde]
    D -- não --> F[Fica quieta]
    D -. banco falhou .-> E
```

## As três execuções disputando a mesma chave

```mermaid
sequenceDiagram
    participant E1 as Execução 1
    participant E2 as Execução 2
    participant E3 as Execução 3
    participant DB as Banco (bot_envio_trava)
    E1->>DB: ganhou? (conversa 999001, "abertura")
    DB-->>E1: true (gravou a trava por 20s)
    E2->>DB: ganhou? (conversa 999001, "abertura")
    DB-->>E2: false (trava ativa)
    E3->>DB: ganhou? (conversa 999001, "abertura")
    DB-->>E3: false (trava ativa)
    Note over E1: só ela envia a saudação
```
