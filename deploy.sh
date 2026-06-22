#!/usr/bin/env bash
# =============================================================================
# deploy.sh — agente-wa-felipe
# Provision + deploy Railway services idempotently
# Usage: ./infra/deploy.sh
# Requires: railway CLI logged in, vars in .env.deploy
# =============================================================================
set -euo pipefail

PROJECT="agente-wa-felipe"

echo "🚀 Iniciando deploy: $PROJECT"

# ── 1. Init / link project ───────────────────────────────────────────────────
railway status >/dev/null 2>&1 || railway init --name "$PROJECT"

# ── 2. Postgres plugin ──────────────────────────────────────────────────────
echo "📦 Verificando Postgres..."
railway variable list --service Postgres >/dev/null 2>&1 \
  || railway add --database postgres
echo "✅ Postgres OK"

# ── 3. Redis plugin ─────────────────────────────────────────────────────────
echo "📦 Verificando Redis..."
railway variable list --service Redis >/dev/null 2>&1 \
  || railway add --database redis
echo "✅ Redis OK"

# ── 4. Waha service ─────────────────────────────────────────────────────────
echo "📦 Verificando serviço Waha..."
railway service waha 2>/dev/null || railway add --service waha --image devlikeapro/waha:latest

# Volume para persistência de sessão
railway volume list --service waha 2>/dev/null | grep -q "sessions" \
  || railway volume add --service waha --mount-path /app/.sessions

# Variáveis do Waha
echo "⚙️  Configurando variáveis Waha..."
echo "  → Defina WHATSAPP_API_KEY quando solicitado (mesma que WAHA_API_KEY_PLAIN no app)"
railway variable set \
  WAHA_LOG_LEVEL=info \
  WAHA_DASHBOARD_ENABLED=true \
  --service waha --skip-deploys

echo "✅ Waha OK"

# ── 5. App service ───────────────────────────────────────────────────────────
echo "📦 Verificando serviço app..."
railway service app 2>/dev/null || railway add --service app

# Domínio público (só o app expõe — Waha fica em private net)
railway domain --service app 2>/dev/null || true

echo "✅ App service OK"

# ── 6. App env vars ─────────────────────────────────────────────────────────
echo "⚙️  Configurando variáveis do app..."
APP_URL=$(railway domain --service app --json 2>/dev/null | python3 -c "import sys,json; print(json.load(sys.stdin).get('url',''))" 2>/dev/null || echo "")

railway variable set \
  WAHA_ENABLED=true \
  WAHA_BASE_URL="http://waha.railway.internal:8080" \
  DEBOUNCE_ENABLED=true \
  DEBOUNCE_WINDOW_MS=5000 \
  DEBOUNCE_MAX_BUFFER=20 \
  DEBOUNCE_KEY_PREFIX=debounce \
  RAG_ENABLED=true \
  DATABASE_URL='${{Postgres.DATABASE_URL}}' \
  REDIS_URL='${{Redis.REDIS_URL}}' \
  --service app --skip-deploys

if [ -n "$APP_URL" ]; then
  railway variable set NEXT_PUBLIC_APP_URL="https://$APP_URL" --service app --skip-deploys
fi

echo ""
echo "⚠️  AÇÃO NECESSÁRIA — defina estas variáveis manualmente no Railway dashboard:"
echo "   App service:"
echo "     GOOGLE_API_KEY=<sua chave Gemini>"
echo "     WAHA_API_KEY_PLAIN=<senha do Waha>"
echo "     WAHA_HMAC_KEY=<string aleatória — ex: \$(openssl rand -hex 32)>"
echo "   Waha service:"
echo "     WHATSAPP_API_KEY=<mesma senha que WAHA_API_KEY_PLAIN>"
echo "     WHATSAPP_HOOK_URL=https://<app-url>/api/webhooks/waha"
echo "     WHATSAPP_HOOK_EVENTS=message,session.status"
echo "     WHATSAPP_HOOK_HMAC_KEY=<mesma string que WAHA_HMAC_KEY>"
echo ""

# ── 7. Run migrations ────────────────────────────────────────────────────────
echo "🗄️  Rodando migrations..."
echo "  → Certifique-se de que DATABASE_URL está setada localmente ou use DATABASE_PUBLIC_URL do Railway"
echo "  → Comando:"
echo "     DB_URL=\$(railway variable list --service Postgres --json | python3 -c \"import sys,json; d=json.load(sys.stdin); print(d.get('DATABASE_PUBLIC_URL',''))\")"
echo "     ( cd apps/web && DATABASE_URL=\"\$DB_URL\" npx prisma migrate deploy )"
echo "     ( cd apps/web && DATABASE_URL=\"\$DB_URL\" npx tsx prisma/seed.ts )"
echo ""

# ── 8. Deploy app ────────────────────────────────────────────────────────────
read -p "▶️  Pronto para fazer deploy do app? [y/N] " confirm
if [[ "$confirm" =~ ^[Yy]$ ]]; then
  railway up --service app --detach
  echo "✅ Deploy iniciado! Acompanhe: railway logs --service app"
fi

echo ""
echo "🎉 Provisioning concluído! Próximos passos:"
echo "   1. Definir variáveis secretas no Railway dashboard (lista acima)"
echo "   2. Rodar migrations (comandos acima)"
echo "   3. Acessar https://<app-url>/dashboard"
echo "   4. Escanear o QR code no WhatsApp"
