# API endpoints

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/health` | Backend health |
| POST | `/api/auth/register` | Register and receive a bearer access token |
| POST | `/api/auth/login` | Sign in and receive a bearer access token |
| GET | `/api/auth/me` | Return the authenticated account |
| GET | `/api/transactions` | List the authenticated user's transactions |
| POST | `/api/transactions` | Add a transaction to the authenticated account |
| DELETE | `/api/transactions/{id}` | Delete an owned transaction |
| POST | `/api/assistant/ask` | Ask the assistant using only owned transactions |

All endpoints except `/api/health`, registration, and login require an `Authorization: Bearer <access_token>` header. Existing transactions without an owner remain unassigned and are excluded from user queries. There is no logout API for stateless access tokens; clients discard their locally stored token to log out.
