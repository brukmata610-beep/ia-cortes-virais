# IA Cortes Virais

App Android que transforma lives longas em cortes curtos com potencial de viralização, legendas automáticas e download dos vídeos.

## Stack

- App: Flutter (Android, APK)
- Backend: Python + FastAPI
- Banco e autenticação: Supabase
- Vídeo: FFmpeg · Transcrição: faster-whisper
- Armazenamento: Cloudflare R2
- IA: Claude API (provedor trocável)

## Estrutura

```
app/        # Flutter (lib/, test/, tools/)
backend/    # FastAPI (app/, tests/, Dockerfile)
supabase/   # migrations e testes de banco
.github/    # workflows de teste e geração do APK
```

## Etapa 1 (concluída)

- Cadastro, login e saída pelo Supabase Auth.
- API com `/health`, `/health/ready` e `/me`.
- Tabelas `profiles` e `projects` com RLS.

## Configuração

Copie `.env.example` para `.env` e preencha. Nunca envie o `.env` para o GitHub.

| Variável | Onde usar |
|---|---|
| `SUPABASE_URL` | servidor e app (formato `https://xxxx.supabase.co`, sem barra no final) |
| `SUPABASE_ANON_KEY` | servidor e app (chave pública) |
| `SUPABASE_SERVICE_ROLE_KEY` | **somente no servidor** (secreta) |

## Rodar o backend

```
cp .env.example .env
docker compose up --build
curl http://localhost:8000/health
```

Testes: `cd backend && pip install -r requirements-dev.txt && pytest`

## Gerar o APK de teste

1. Em Settings → Secrets and variables → Actions, crie `SUPABASE_URL`, `SUPABASE_ANON_KEY` e `API_URL`.
2. Em Actions → **Gerar APK (teste)** → Run workflow.
3. Baixe o artifact `ia-cortes-virais-apk-teste` no fim da execução.

## Próximas etapas

2. Hospedar o backend e a fila de tarefas
3. Upload de vídeos para o R2
4. Transcrição
5. Análise por IA
6. Corte, legendas e render
7. Download, APK final e polimento
