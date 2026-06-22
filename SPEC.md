# SPEC — agente-wa-felipe

> Gerado automaticamente pelo Setup Wizard em 2026-06-22

## Configuração

| Parâmetro | Valor |
|---|---|
| Projeto Railway | `agente-wa-felipe` |
| Canal | WhatsApp · Waha Core (GOWS free) |
| Debounce | Redis sliding window, 5s |
| LLM | Google Gemini (`gemini-3-flash-preview`) |
| Embedding | `gemini-embedding-2` (fallback: `gemini-embedding-001`) |
| RAG | pgvector (dimensão 768) |
| Handoff humano | Sim (`conversation.aiEnabled = false`) |

## Serviços Railway

| Serviço | Imagem / Tipo | Rede |
|---|---|---|
| `app` | Next.js 15 standalone (Dockerfile) | pública (`railway domain`) |
| `Postgres` | Plugin nativo Railway | privada |
| `Redis` | Plugin nativo Railway | privada |
| `waha` | `devlikeapro/waha:latest` | privada (porta 8080) |

## Arquitetura do fluxo de mensagem

```
WhatsApp → Waha → POST /api/webhooks/waha
                      │
                 HMAC verify (sha512)
                      │
                 Dedup (providerMsgId)
                      │
                 Debounce (Redis, 5s sliding window)
                      │
                 AI Rules evaluate()
                      │
              ┌───────┴────────┐
           respond           drop/handoff/static
              │
         RAG retrieve (pgvector, top-5)
              │
         chatGemini()
              │
         Waha sendText()
              │
         DB persist + Usage record
```

## Variáveis de ambiente necessárias

### Serviço `app`
```
DATABASE_URL=${{Postgres.DATABASE_URL}}
REDIS_URL=${{Redis.REDIS_URL}}
NEXT_PUBLIC_APP_URL=https://<app>.up.railway.app
GOOGLE_API_KEY=<sua chave>
WAHA_ENABLED=true
WAHA_BASE_URL=http://waha.railway.internal:8080
WAHA_API_KEY_PLAIN=<senha do waha>
WAHA_HMAC_KEY=<string aleatória>
DEBOUNCE_ENABLED=true
DEBOUNCE_WINDOW_MS=5000
RAG_ENABLED=true
```

### Serviço `waha`
```
WHATSAPP_API_KEY=<mesma senha que WAHA_API_KEY_PLAIN>
WHATSAPP_HOOK_URL=https://<app>/api/webhooks/waha
WHATSAPP_HOOK_EVENTS=message,session.status
WHATSAPP_HOOK_HMAC_KEY=<mesma string que WAHA_HMAC_KEY>
```

## Checklist de deploy

- [ ] `railway login` funcionando
- [ ] `./infra/deploy.sh` executado com sucesso
- [ ] Variáveis secretas definidas no Railway dashboard
- [ ] Migrations rodadas: `DATABASE_URL=... npx prisma migrate deploy`
- [ ] Seed rodado: `DATABASE_URL=... npx tsx prisma/seed.ts`
- [ ] App acessível em `https://<app>.up.railway.app/dashboard`
- [ ] QR code aparece na dashboard → escanear com WhatsApp
- [ ] Enviar "oi" no WhatsApp → receber resposta do agente

## Gotchas aplicados (pré-mitigações do wizard)

- ✅ Prisma pinado em `^6.x` (Prisma 7 quebra `url = env()`)
- ✅ Migrate NÃO roda no Dockerfile CMD (evita crash por deps transitivas)
- ✅ Webhook subscreve só `["message", "session.status"]` (evita duplicatas `message.any`)
- ✅ `ensureContactIdentity` usa create-then-findUnique (evita race P2002)
- ✅ Dedup por `providerMsgId` antes de qualquer write
- ✅ WAHA_BASE_URL aponta para porta 8080 (não 3000)
- ✅ `HOSTNAME=0.0.0.0` no Dockerfile (Railway private net é IPv6)
- ✅ CSS usa `--font-sans` / `--font-mono` exatos (Alien Green theme)
- ✅ `<html className="dark">` forçado no root layout
