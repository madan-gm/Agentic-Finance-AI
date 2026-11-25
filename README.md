# Agentic Finance AI

A starter monorepo for a personal finance platform with a React web app, Flutter mobile app, FastAPI backend, PostgreSQL persistence, and a custom multi-agent orchestration layer.

## Current starter capabilities
- FastAPI health endpoint and PostgreSQL-backed transaction APIs
- Modular agent stubs and central orchestrator
- React/Vite dashboard starter
- Flutter mobile starter
- PostgreSQL schema and sample CSV data
- Environment-variable template

> The backend verifies PostgreSQL connectivity at startup and expects the existing `transactions` table. It does not create or reset database tables. Configure `DATABASE_URL` and a cryptographically random `JWT_SECRET_KEY` of at least 32 bytes in `backend/.env`; URL-encode reserved characters in the database URL. Apply the auth/ownership migration manually as described below before starting the API. Do not upload real bank statements or sensitive financial data during early testing.

Generate a signing secret in PowerShell without placing it in source control:

```powershell
py -c "import secrets; print(secrets.token_hex(32))"
```

Copy the generated value into the ignored `backend/.env` as `JWT_SECRET_KEY=...`. Keep it private and use a separate secret in every deployment environment.

## 1. Backend setup (Windows PowerShell)

```powershell
cd backend
py -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
uvicorn app.main:app --reload
```

Backend: http://127.0.0.1:8000  
API docs: http://127.0.0.1:8000/docs  
Health: http://127.0.0.1:8000/api/health

### Gemini transaction categorization

The backend first uses deterministic category rules and calls Gemini only when
those rules are inconclusive. Set `GEMINI_API_KEY` in the ignored
`backend/.env`; optionally set `GEMINI_MODEL` (default `gemini-3.5-flash-lite`),
`CATEGORIZATION_CONFIDENCE_THRESHOLD` (default `0.8`),
`GEMINI_CONFIDENCE_THRESHOLD` (default `0.85`), and
`GEMINI_TIMEOUT_SECONDS` (default `60`). Gemini receives only the transaction
description and type; explicit categories bypass AI categorization.

To check connectivity from the `backend` directory without printing the key:

```powershell
python scripts\check_gemini_connection.py
```

### Gemini financial assistant explanations

The assistant first runs the existing deterministic analysis, budget, savings,
and monitoring agents. Gemini is used only to add a short qualitative
explanation of their validated results; the assistant appends its deterministic
answer as the source of all financial amounts. Gemini output containing
numerical claims is rejected. If Gemini is not configured, times out, returns
an empty or invalid response, is rate-limited, or is otherwise unavailable, the
deterministic answer is returned unchanged.

The Gemini request contains the user's question and a bounded, allow-listed
subset of that user's specialist-agent results. Raw transactions, transaction
descriptions, account identifiers, passwords, JWTs, and API keys are not sent.
Gemini never performs calculations or writes to the database. Keep
`GEMINI_API_KEY` in the ignored `backend/.env`; it is never used by the Flutter
client. The defaults are `GEMINI_MODEL=gemini-3.5-flash-lite` and
`GEMINI_TIMEOUT_SECONDS=60`; override them through backend environment
variables as needed.

### Apply the authentication migration (manual)

After backing up the PostgreSQL database and configuring `DATABASE_URL`, run from `backend`:

```powershell
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
alembic upgrade head
```

This creates `users` if needed and adds a nullable `transactions.user_id` foreign key/index. Existing transactions deliberately remain ownerless and are not shown to any account. The application never creates or migrates schema at startup. Set `JWT_SECRET_KEY` to a cryptographically random secret (at least 32 random bytes); never use a development default in production. The access token lifetime defaults to 60 minutes and can be changed with `ACCESS_TOKEN_EXPIRE_MINUTES`.

### Monthly budgets

The budget migration adds a `budgets` table and creates the existing
`transactions.user_id` index if it is missing. The new table references `users`,
stores positive monthly category limits, records approval state, and enforces
one budget per user/month/category (case-insensitive). Existing user and
transaction records are not changed. The recommendations endpoint uses the
previous three complete months of that authenticated user's transactions and
returns suggestions only; it does not save or approve them. Updating a saved
budget requires `confirm_change: true`.

This existing database has no `alembic_version` table. Do **not** run
`alembic upgrade head` directly, because the initial authentication migration
would try to create tables that already exist. After confirming the existing
`users` and transaction-ownership schema matches the initial migration
baseline, run these commands from `backend`:

```powershell
.\.venv\Scripts\Activate.ps1
alembic stamp 0001_user_auth
alembic upgrade head
```

`alembic stamp` records the already-existing baseline and does not execute its
DDL. Back up the database first. If the schema has drifted from that baseline,
reconcile its migration history with your database administrator before
stamping. Do not downgrade the budget migration: its downgrade is intentionally
blocked to prevent accidental deletion of users' budgets.

The authenticated budget API includes:

- `POST /api/budgets` to create an approved category limit (`year`, `month`,
  `category`, and positive `amount`).
- `GET /api/budgets?year=2026&month=5` to view approved limits, actual spending,
  remaining amounts, utilization, and threshold warnings.
- `PUT /api/budgets/{budget_id}` to change a limit with
  `{"amount":"250.00","confirm_change":true}`.
- `POST /api/budgets/recommendations` to receive non-persistent suggestions
  based on the previous three complete months. An optional
  `monthly_savings_goal` caps the suggested total against historical monthly
  income.

## 2. Web setup

Open another terminal:

```powershell
cd web
npm install
npm run dev
```

Web app: http://localhost:5173

The React app expects the backend at `http://127.0.0.1:8000`. Change `VITE_API_BASE_URL` in `web/.env` if needed. It keeps the bearer token in tab-scoped `sessionStorage`.

## 3. Flutter mobile setup

The runnable Flutter client and Android runner are in `frontend/` (the `mobile/` directory is source-only and has no Android runner). Install Flutter and Android Studio, then:

```powershell
cd frontend
flutter pub get
flutter run
```

The Flutter client stores tokens with `flutter_secure_storage` on Android. Android emulator builds use `http://10.0.2.2:8000`; for a physical phone, pass `--dart-define=API_BASE_URL=http://<LAN-IP>:8000`. Use an HTTPS API for release builds.

### Flutter Web

The same Flutter app can run in Chrome. Use a fixed allowed origin/port:

```powershell
cd frontend
flutter pub get
flutter run -d chrome --web-port 5000
```

Its API base URL is `http://127.0.0.1:8000` in `frontend/lib/services/api_service.dart`. `CORS_ORIGINS` in `backend/.env` must list the exact frontend origin.

On Android, `flutter_secure_storage` stores tokens using the platform's protected storage. Flutter Web uses browser cryptography-backed storage, but browser-held sessions are not equivalent to Android Keystore: same-origin script execution/XSS can still misuse an active session. Use HTTPS in deployment, apply a strict Content Security Policy, and prevent XSS; do not store passwords in browser storage.

## 4. Suggested development order
1. Run backend and web starter.
2. Build PostgreSQL persistence and authentication.
3. Complete transaction entry and CSV import.
4. Implement categorization and financial analytics.
5. Implement each agent and orchestrator.
6. Add budget and savings goal workflows.
7. Expand the authenticated Flutter screens and API integration.
8. Add tests, security controls and evaluation.

## Important safety boundaries
- Never store bank passwords, UPI PINs or OTPs.
- Do not connect to payment rails or initiate transfers.
- Keep financial recommendations informational and user-approved.
- Authentication and per-user transaction isolation are implemented; review deployment settings and migrate the database before handling real personal data.
