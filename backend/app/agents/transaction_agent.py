from app.agents.base_agent import BaseAgent

class TransactionAgent(BaseAgent):
    name = "transaction"

    def run(self, context: dict) -> dict:
        return {"agent": self.name, "status": "ready", "message": "Transaction input validation and normalization will live here."}
