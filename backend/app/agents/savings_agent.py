from dataclasses import dataclass
from datetime import date, datetime
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from typing import Literal

from app.agents.base_agent import BaseAgent

_CENT = Decimal("0.01")
_FORECAST_MONTHS = 3


@dataclass
class _MonthlyTotals:
    income: Decimal = Decimal("0")
    expenses: Decimal = Decimal("0")
    income_count: int = 0
    expense_count: int = 0


class SavingsAgent(BaseAgent):
    name = "savings"

    def run(self, context: dict) -> dict:
        analysis = context.get("analysis")
        if not isinstance(analysis, dict):
            analysis = {}

        monthly_income = self._decimal(analysis.get("monthly_income"))
        monthly_expenses = self._decimal(analysis.get("monthly_expenses"))
        monthly_savings = self._decimal(analysis.get("monthly_savings"))
        savings_rate = (
            (monthly_savings / monthly_income * 100).quantize(
                Decimal("0.01"),
                rounding=ROUND_HALF_UP,
            )
            if monthly_income > 0
            else None
        )

        today = date.today()
        current_month = f"{today.year:04d}-{today.month:02d}"
        monthly_breakdowns = analysis.get("monthly_category_breakdowns")
        breakdown = (
            monthly_breakdowns.get(current_month)
            if isinstance(monthly_breakdowns, dict)
            else None
        )
        if not isinstance(breakdown, dict):
            breakdown = analysis.get("category_breakdown")
        if not isinstance(breakdown, dict):
            breakdown = {}
        ranked_categories = []
        for category, raw_amount in breakdown.items():
            amount = self._decimal(raw_amount)
            if amount > 0 and isinstance(category, str) and category.strip():
                ranked_categories.append((category.strip(), amount))
        ranked_categories.sort(key=lambda item: (-item[1], item[0].casefold()))

        budget = context.get("budget")
        if not isinstance(budget, dict):
            budget = {}
        warnings = budget.get("warnings")
        if not isinstance(warnings, list):
            warnings = []
        flagged_categories = {
            item.get("category", "").casefold()
            for item in warnings
            if isinstance(item, dict)
            and isinstance(item.get("category"), str)
        }

        recommendations = []
        for category, _ in ranked_categories[:3]:
            if category.casefold() in flagged_categories:
                recommendations.append(
                    {
                        "category": category,
                        "recommendation": (
                            "Review discretionary purchases in this category "
                            "and compare upcoming spending with its budget limit."
                        ),
                        "reason": "This category is approaching or exceeding its approved budget.",
                    }
                )
            else:
                recommendations.append(
                    {
                        "category": category,
                        "recommendation": (
                            "Review recurring and discretionary purchases in "
                            "this high-spending category for possible reductions."
                        ),
                        "reason": (
                            "It is one of the largest categories in the "
                            "recorded expense breakdown."
                        ),
                    }
                )

        goal = self._optional_decimal(
            context.get("monthly_savings_goal", context.get("savings_goal"))
        )
        goal_status = None
        if goal is not None and monthly_income > 0:
            goal_status = "met" if monthly_savings >= goal else "not_met"

        return {
            "agent": self.name,
            "monthly_income": monthly_income,
            "monthly_expenses": monthly_expenses,
            "monthly_savings": monthly_savings,
            "savings_rate": savings_rate,
            "monthly_savings_goal": goal,
            "savings_goal_status": goal_status,
            "recommendations": recommendations,
            "data_available": bool(analysis.get("transaction_count")),
            "next_month_forecast": self._forecast(context.get("transactions")),
        }

    @classmethod
    def _forecast(cls, transactions: object) -> dict:
        today = date.today()
        current_month = (today.year, today.month)
        monthly_totals: dict[str, _MonthlyTotals] = {}

        for transaction in cls._records(transactions):
            transaction_type = transaction.get("type")
            if transaction_type not in ("income", "expense"):
                continue
            transaction_date = cls._parse_date(transaction.get("date"))
            amount = cls._decimal(transaction.get("amount"))
            if (
                transaction_date is None
                or (transaction_date.year, transaction_date.month) >= current_month
                or amount <= 0
            ):
                continue

            month_key = transaction_date.strftime("%Y-%m")
            month = monthly_totals.setdefault(month_key, _MonthlyTotals())
            if transaction_type == "income":
                month.income += amount
                month.income_count += 1
            else:
                month.expenses += amount
                month.expense_count += 1

        historical_months = sorted(monthly_totals)[-_FORECAST_MONTHS:]
        month_count = len(historical_months)
        income_count = sum(
            monthly_totals[month].income_count
            for month in historical_months
        )
        expense_count = sum(
            monthly_totals[month].expense_count
            for month in historical_months
        )
        missing_data = []
        if income_count == 0:
            missing_data.append("income")
        if expense_count == 0:
            missing_data.append("expenses")

        average_income = cls._historical_average(
            monthly_totals, historical_months, "income", income_count
        )
        average_expenses = cls._historical_average(
            monthly_totals, historical_months, "expenses", expense_count
        )
        enough_history = month_count == _FORECAST_MONTHS
        forecast_available = enough_history and not missing_data

        if not enough_history:
            status = "insufficient_history"
        elif missing_data:
            status = "missing_" + "_and_".join(missing_data)
        else:
            status = "available"

        estimated_income = average_income if forecast_available else None
        estimated_expenses = average_expenses if forecast_available else None
        estimated_savings = (
            (estimated_income - estimated_expenses).quantize(
                _CENT,
                rounding=ROUND_HALF_UP,
            )
            if estimated_income is not None and estimated_expenses is not None
            else None
        )
        estimated_savings_rate = (
            (estimated_savings / estimated_income * 100).quantize(
                _CENT,
                rounding=ROUND_HALF_UP,
            )
            if estimated_income is not None
            and estimated_income > 0
            and estimated_savings is not None
            else None
        )

        return {
            "forecast_status": status,
            "is_available": forecast_available,
            "historical_months_used": month_count,
            "required_historical_months": _FORECAST_MONTHS,
            "historical_months": historical_months,
            "missing_data": missing_data,
            "average_historical_monthly_income": average_income,
            "average_historical_monthly_expenses": average_expenses,
            "estimated_next_month_income": estimated_income,
            "estimated_next_month_expenses": estimated_expenses,
            "estimated_next_month_savings": estimated_savings,
            "estimated_savings_rate": estimated_savings_rate,
        }

    @staticmethod
    def _historical_average(
        monthly_totals: dict[str, _MonthlyTotals],
        months: list[str],
        field: Literal["income", "expenses"],
        transaction_count: int,
    ) -> Decimal | None:
        if not months or transaction_count == 0:
            return None
        if field == "income":
            total = sum(
                (monthly_totals[month].income for month in months),
                Decimal("0"),
            )
        else:
            total = sum(
                (monthly_totals[month].expenses for month in months),
                Decimal("0"),
            )
        return (total / Decimal(len(months))).quantize(
            _CENT,
            rounding=ROUND_HALF_UP,
        )

    @staticmethod
    def _records(value: object) -> list[dict]:
        if not isinstance(value, (list, tuple)):
            return []
        return [
            item if isinstance(item, dict) else vars(item)
            for item in value
            if isinstance(item, dict) or hasattr(item, "__dict__")
        ]

    @staticmethod
    def _parse_date(value: object) -> date | None:
        if isinstance(value, datetime):
            return value.date()
        if isinstance(value, date):
            return value
        if isinstance(value, str):
            try:
                return date.fromisoformat(value[:10])
            except ValueError:
                return None
        return None

    @staticmethod
    def _decimal(value: object) -> Decimal:
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, ValueError, TypeError):
            return Decimal("0.00")
        return amount if amount.is_finite() else Decimal("0.00")

    @classmethod
    def _optional_decimal(cls, value: object) -> Decimal | None:
        if value is None:
            return None
        amount = cls._decimal(value)
        if amount < 0:
            return None
        return amount
