import re
import unicodedata
from collections import Counter
from decimal import Decimal, InvalidOperation

from app.agents.base_agent import BaseAgent


class MonitoringAgent(BaseAgent):
    name = "monitoring"

    def run(self, context: dict) -> dict:
        analysis = context.get("analysis")
        if not isinstance(analysis, dict):
            analysis = {}
        budget = context.get("budget")
        if not isinstance(budget, dict):
            budget = {}

        alerts = []
        seen: set[tuple[str, str, str]] = set()

        unusual_expenses = analysis.get("unusual_expenses")
        if isinstance(unusual_expenses, list):
            for item in unusual_expenses:
                if not isinstance(item, dict):
                    continue
                description = str(item.get("description") or "Expense")
                category = str(item.get("category") or "Uncategorized")
                key = ("unusual_expense", category.casefold(), description.casefold())
                self._append_once(
                    alerts,
                    seen,
                    key,
                    {
                        "type": "unusual_expense",
                        "severity": "warning",
                        "category": category,
                        "description": description,
                        "amount": item.get("amount"),
                        "date": item.get("date"),
                        "reason": str(
                            item.get("reason")
                            or "This expense is unusually high compared with the recorded history."
                        ),
                    },
                )

        warnings = budget.get("warnings")
        if isinstance(warnings, list):
            for item in warnings:
                if not isinstance(item, dict):
                    continue
                category = str(item.get("category") or "Uncategorized")
                state = item.get("status")
                if state not in ("approaching", "at_limit", "exceeded"):
                    continue
                key = ("budget", category.casefold(), str(state))
                self._append_once(
                    alerts,
                    seen,
                    key,
                    {
                        "type": "budget_limit",
                        "severity": "critical" if state == "exceeded" else "warning",
                        "category": category,
                        "status": state,
                        "reason": str(item.get("message") or "Budget limit warning."),
                        "budget_amount": item.get("budget_amount"),
                        "actual_spending": item.get("actual_spending"),
                        "utilization_percent": item.get("utilization_percent"),
                    },
                )

        transactions = context.get("transactions")
        description_counts: dict[str, int] = Counter()
        descriptions: dict[str, str] = {}
        category_counts: dict[str, int] = Counter()
        category_names: dict[str, str] = {}
        if isinstance(transactions, (list, tuple)):
            for transaction in transactions:
                if not isinstance(transaction, dict) or transaction.get("type") != "expense":
                    continue
                amount = self._positive_amount(transaction.get("amount"))
                if not amount:
                    continue

                description = " ".join(
                    str(transaction.get("description") or "").split()
                )
                normalized_description = self._normalize(description)
                if normalized_description:
                    description_counts[normalized_description] += 1
                    descriptions.setdefault(normalized_description, description)

                category = " ".join(
                    str(transaction.get("category") or "Uncategorized").split()
                )
                normalized_category = category.casefold()
                category_counts[normalized_category] += 1
                category_names.setdefault(normalized_category, category)

        for normalized, count in description_counts.items():
            if count < 3:
                continue
            description = descriptions[normalized]
            key = ("repeated_description", normalized, "")
            self._append_once(
                alerts,
                seen,
                key,
                {
                    "type": "repeated_spending",
                    "severity": "info",
                    "description": description,
                    "occurrences": count,
                    "reason": (
                        f"The same expense description appears {count} times "
                        "in the supplied transaction history."
                    ),
                },
            )

        for normalized, count in category_counts.items():
            if count < 3:
                continue
            category = category_names[normalized]
            key = ("repeated_category", normalized, "")
            self._append_once(
                alerts,
                seen,
                key,
                {
                    "type": "repeated_category_spending",
                    "severity": "info",
                    "category": category,
                    "occurrences": count,
                    "reason": (
                        f"There are {count} expense transactions in this "
                        "category in the supplied transaction history."
                    ),
                },
            )

        return {
            "agent": self.name,
            "alerts": alerts,
            "alert_count": len(alerts),
            "data_available": bool(context.get("transactions")),
        }

    @staticmethod
    def _append_once(
        alerts: list[dict],
        seen: set[tuple[str, str, str]],
        key: tuple[str, str, str],
        alert: dict,
    ) -> None:
        if key in seen:
            return
        seen.add(key)
        alerts.append(alert)

    @staticmethod
    def _normalize(value: str) -> str:
        value = unicodedata.normalize("NFKC", value).casefold()
        return " ".join(re.findall(r"[^\W_]+", value))

    @staticmethod
    def _positive_amount(value: object) -> bool:
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, ValueError, TypeError):
            return False
        return amount.is_finite() and amount > 0
