import logging
from datetime import date
from decimal import Decimal

from app.agents.analysis_agent import AnalysisAgent
from app.agents.assistant_agent import AssistantAgent
from app.agents.budget_agent import BudgetAgent
from app.agents.monitoring_agent import MonitoringAgent
from app.agents.savings_agent import SavingsAgent

logger = logging.getLogger(__name__)

_FINANCIAL_TERMS = (
    "spend",
    "expense",
    "transaction",
    "money",
    "financial",
    "budget",
    "saving",
    "save",
    "income",
    "balance",
    "category",
    "alert",
    "unusual",
    "reduce",
    "cut",
    "overspend",
    "limit",
    "summary",
    "analy",
    "cash",
    "bill",
    "month",
    "charge",
    "repeat",
    "forecast",
    "predict",
    "next month",
    "next-month",
    "financial position",
)


class AgentOrchestrator:
    """Routes finance questions to deterministic specialist agents."""

    def __init__(self):
        self.analysis = AnalysisAgent()
        self.budget = BudgetAgent()
        self.savings = SavingsAgent()
        self.monitoring = MonitoringAgent()
        self.assistant = AssistantAgent()

    def handle_request(
        self,
        message: str,
        transactions: list[dict],
        budgets: list[dict] | None = None,
        monthly_savings_goal: Decimal | None = None,
    ) -> dict:
        safe_message = message if isinstance(message, str) else ""
        safe_transactions = (
            transactions
            if isinstance(transactions, list)
            else []
        )
        safe_budgets = budgets if isinstance(budgets, list) else []
        invoked: list[str] = []
        errors: list[str] = []
        results: dict[str, dict] = {}
        intent = self._route(safe_message)
        current_date = date.today()

        if intent["analysis"]:
            invoked.append("analysis")
            analysis = self._run(
                self.analysis,
                {"transactions": safe_transactions},
                errors,
            )
            if analysis is not None:
                results["analysis"] = analysis

        should_run_budget = intent["budget"] or (
            intent["savings"] and bool(safe_budgets)
        )
        if "analysis" in results and should_run_budget:
            invoked.append("budget")
            budget = self._run(
                self.budget,
                {
                    "transactions": safe_transactions,
                    "budgets": safe_budgets,
                    "analysis": results["analysis"],
                    "year": current_date.year,
                    "month": current_date.month,
                    "recommend": intent["recommend"],
                    "monthly_savings_goal": monthly_savings_goal,
                },
                errors,
            )
            if budget is not None:
                results["budget"] = budget

        if "analysis" in results and intent["savings"]:
            invoked.append("savings")
            savings = self._run(
                self.savings,
                {
                    "analysis": results["analysis"],
                    "budget": results.get("budget", {}),
                    "transactions": safe_transactions,
                    "monthly_savings_goal": monthly_savings_goal,
                },
                errors,
            )
            if savings is not None:
                results["savings"] = savings

        if "analysis" in results and intent["monitoring"]:
            invoked.append("monitoring")
            monitoring = self._run(
                self.monitoring,
                {
                    "transactions": safe_transactions,
                    "analysis": results["analysis"],
                    "budget": results.get("budget", {}),
                },
                errors,
            )
            if monitoring is not None:
                results["monitoring"] = monitoring

        assistant_context = {
            "message": safe_message,
            "agent_errors": errors,
            **results,
        }
        try:
            response = self.assistant.run(assistant_context)
            answer = response.get("answer")
            if not isinstance(answer, str) or not answer.strip():
                raise ValueError("Assistant returned no answer.")
        except Exception as error:
            logger.warning(
                "Assistant agent unavailable (%s).",
                type(error).__name__,
            )
            errors.append("assistant")
            answer = (
                "I could not complete that analysis right now. Please try again."
            )

        return {
            "orchestrator": "completed",
            "agents_invoked": invoked + ["assistant"],
            "analysis": results.get("analysis"),
            **{
                name: results[name]
                for name in ("budget", "savings", "monitoring")
                if name in results
            },
            "response": answer,
            **({"agent_errors": errors} if errors else {}),
        }

    @staticmethod
    def _route(message: str) -> dict[str, bool]:
        normalized = message.casefold()
        forecast_intent = any(
            term in normalized
            for term in (
                "forecast",
                "predict",
                "next month",
                "next-month",
                "financial position",
            )
        )
        is_financial = forecast_intent or any(
            term in normalized for term in _FINANCIAL_TERMS
        )
        budget_intent = any(
            term in normalized
            for term in (
                "budget",
                "limit",
                "over budget",
                "exceeding budget",
                "overspend",
            )
        )
        savings_intent = forecast_intent or any(
            term in normalized
            for term in (
                "saving",
                "save",
                "reduce",
                "cut",
                "lower",
                "spend less",
            )
        )
        monitoring_intent = any(
            term in normalized
            for term in (
                "alert",
                "unusual",
                "repeat",
                "repeated",
                "monitor",
                "exceed",
                "approaching",
                "over budget",
            )
        )
        recommendation_intent = any(
            term in normalized
            for term in ("plan", "recommend", "suggest", "create", "set a budget")
        )

        return {
            "analysis": is_financial,
            "budget": is_financial and budget_intent,
            "savings": is_financial and savings_intent,
            "forecast": forecast_intent,
            "monitoring": is_financial and monitoring_intent,
            "recommend": recommendation_intent,
        }

    @staticmethod
    def _run(agent, context: dict, errors: list[str]) -> dict | None:
        try:
            result = agent.run(context)
            if not isinstance(result, dict):
                raise ValueError("Agent returned an invalid result.")
            if result.get("error"):
                raise ValueError("Agent reported a failure.")
            return result
        except Exception as error:
            logger.warning(
                "%s agent unavailable (%s).",
                agent.name,
                type(error).__name__,
            )
            errors.append(agent.name)
            return None
