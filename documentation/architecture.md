# Architecture notes

## Runtime flow
1. React or Flutter sends an authenticated API request.
2. FastAPI validates the request and user permissions.
3. A service/repository loads only the requesting user's records.
4. The orchestrator selects the required agent workflow.
5. Deterministic analytics calculate totals, trends and constraints.
6. LLM-generated explanations may summarize validated results.
7. The API returns structured results to the client.

## Agent contract
Each agent should receive a minimal context object and return structured JSON:
- `agent`: agent identifier
- `status`: success / needs_input / failed
- `data`: validated result
- `evidence`: transaction IDs or calculation references
- `warnings`: assumptions and limitations

## Safety
Agents must not directly execute payments, access credentials, or modify budgets without user confirmation. Financial arithmetic and database writes belong in validated backend services, not free-form model output.
