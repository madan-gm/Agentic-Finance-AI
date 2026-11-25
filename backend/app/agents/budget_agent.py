from collections import defaultdict
from datetime import date, datetime
from decimal import Decimal, InvalidOperation, ROUND_DOWN, ROUND_HALF_UP

from app.agents.base_agent import BaseAgent

_CENT = Decimal("0.01")
_ZERO = Decimal("0.00")
_APPROACHING_THRESHOLD = Decimal("80")
_HISTORY_MONTHS = 3


class BudgetAgent(BaseAgent):
    name = "budget"

    def run(self, context: dict) -> dict:
        today = date.today()
        year = self._positive_int(context.get("year")) or today.year
        month = context.get("month")
        if not isinstance(month, int) or isinstance(month, bool) or not 1 <= month <= 12:
            month = today.month

        tracking, warnings = self._track(
            context.get("transactions", []),
            context.get("budgets", []),
            year,
            month,
        )
        response = {
            "agent": self.name,
            "year": year,
            "month": month,
            "budgets": tracking,
            "warnings": warnings,
        }
        analysis = context.get("analysis")
        if isinstance(analysis, dict):
            response["analysis_summary"] = {
                "transaction_count": analysis.get("transaction_count", 0),
                "highest_spending_category": analysis.get(
                    "highest_spending_category"
                ),
            }

        if context.get("recommend"):
            recommendations, average_income = self._recommend(
                context.get("transactions", []),
                year,
                month,
                context.get("monthly_savings_goal"),
            )
            response.update(
                {
                    "history_months": _HISTORY_MONTHS,
                    "average_monthly_income": average_income,
                    "monthly_savings_goal": self._optional_amount(
                        context.get("monthly_savings_goal")
                    ),
                    "recommendations": recommendations,
                    "is_suggestion": True,
                    "is_approved": False,
                }
            )
        else:
            response["is_suggestion"] = False

        return response

    @classmethod
    def _track(
        cls,
        transactions: object,
        budgets: object,
        year: int,
        month: int,
    ) -> tuple[list[dict], list[dict]]:
        spending: dict[str, Decimal] = defaultdict(lambda: _ZERO)
        display_names: dict[str, str] = {}
        target_period = (year, month)

        for transaction in cls._records(transactions):
            if transaction.get("type") != "expense":
                continue
            transaction_date = cls._parse_date(transaction.get("date"))
            amount = cls._amount(transaction.get("amount"))
            if (
                transaction_date is None
                or (transaction_date.year, transaction_date.month) != target_period
                or amount is None
                or amount <= 0
            ):
                continue

            category = cls._category(transaction.get("category"))
            key = category.casefold()
            display_names.setdefault(key, category)
            spending[key] += amount

        approved_budgets: dict[str, tuple[str, Decimal, bool, object]] = {}
        for budget in cls._records(budgets):
            category = cls._category(budget.get("category"))
            amount = cls._amount(budget.get("amount"))
            if amount is None or amount <= 0:
                continue
            approved = budget.get("is_approved", True) is True
            if not approved:
                continue
            key = category.casefold()
            approved_budgets[key] = (
                category,
                amount,
                approved,
                budget.get("id"),
            )
            display_names[key] = category

        categories = sorted(
            set(spending) | set(approved_budgets),
            key=lambda key: display_names[key].casefold(),
        )
        tracking: list[dict] = []
        warnings: list[dict] = []

        for key in categories:
            category = display_names[key]
            actual = spending.get(key, _ZERO).quantize(_CENT)
            saved_budget = approved_budgets.get(key)
            if saved_budget is None:
                tracking.append(
                    {
                        "category": category,
                        "budget_id": None,
                        "budget_amount": None,
                        "actual_spending": actual,
                        "remaining": None,
                        "utilization_percent": None,
                        "status": "unbudgeted",
                        "is_approved": False,
                        "is_suggestion": False,
                    }
                )
                continue

            _, limit, is_approved, budget_id = saved_budget
            remaining = (limit - actual).quantize(_CENT)
            utilization = (actual / limit * 100).quantize(
                _CENT,
                rounding=ROUND_HALF_UP,
            )
            if actual > limit:
                state = "exceeded"
                warning_state = "exceeded"
                message = "Spending has exceeded the approved category budget."
            elif actual == limit:
                state = "at_limit"
                warning_state = "at_limit"
                message = "Spending has reached the approved category budget."
            elif utilization >= _APPROACHING_THRESHOLD:
                state = "approaching"
                warning_state = "approaching"
                message = "Spending has reached at least 80% of the approved budget."
            else:
                state = "under_limit"
                warning_state = None
                message = ""

            tracking.append(
                {
                    "category": category,
                    "budget_id": budget_id,
                    "budget_amount": limit,
                    "actual_spending": actual,
                    "remaining": remaining,
                    "utilization_percent": utilization,
                    "status": state,
                    "is_approved": is_approved,
                    "is_suggestion": False,
                }
            )
            if warning_state:
                warnings.append(
                    {
                        "category": category,
                        "status": warning_state,
                        "message": message,
                        "budget_amount": limit,
                        "actual_spending": actual,
                        "utilization_percent": utilization,
                    }
                )

        return tracking, warnings

    @classmethod
    def _recommend(
        cls,
        transactions: object,
        year: int,
        month: int,
        monthly_savings_goal: object,
    ) -> tuple[list[dict], Decimal]:
        target_month_index = year * 12 + month - 1
        first_history_index = target_month_index - _HISTORY_MONTHS
        first_history = date(
            first_history_index // 12,
            first_history_index % 12 + 1,
            1,
        )
        target_start = date(year, month, 1)

        category_totals: dict[str, Decimal] = defaultdict(lambda: _ZERO)
        category_names: dict[str, str] = {}
        income_total = _ZERO

        for transaction in cls._records(transactions):
            transaction_date = cls._parse_date(transaction.get("date"))
            amount = cls._amount(transaction.get("amount"))
            if (
                transaction_date is None
                or amount is None
                or amount <= 0
                or not first_history <= transaction_date < target_start
            ):
                continue

            if transaction.get("type") == "income":
                income_total += amount
            elif transaction.get("type") == "expense":
                category = cls._category(transaction.get("category"))
                key = category.casefold()
                category_names.setdefault(key, category)
                category_totals[key] += amount

        average_income = (income_total / _HISTORY_MONTHS).quantize(
            _CENT,
            rounding=ROUND_HALF_UP,
        )
        averages = {
            key: (total / _HISTORY_MONTHS).quantize(
                _CENT,
                rounding=ROUND_HALF_UP,
            )
            for key, total in category_totals.items()
        }
        goal = cls._optional_amount(monthly_savings_goal)
        recommendation_cap = (
            max(average_income - (goal or _ZERO), _ZERO)
            if average_income > 0
            else None
        )
        total_recommended = sum(averages.values(), _ZERO)
        cap_reason = (
            "average monthly income less the supplied savings goal"
            if goal is not None
            else "average monthly income"
        )

        if (
            recommendation_cap is not None
            and total_recommended > recommendation_cap
            and total_recommended > 0
        ):
            scale = recommendation_cap / total_recommended
            averages = {
                key: (amount * scale).quantize(_CENT, rounding=ROUND_DOWN)
                for key, amount in averages.items()
            }

        recommendations = [
            {
                "category": category_names[key],
                "suggested_monthly_limit": amount,
                "average_monthly_spending": (
                    category_totals[key] / _HISTORY_MONTHS
                ).quantize(_CENT, rounding=ROUND_HALF_UP),
                "rationale": cls._recommendation_rationale(
                    recommendation_cap is not None
                    and total_recommended > recommendation_cap,
                    cap_reason,
                    average_income > 0,
                ),
            }
            for key, amount in averages.items()
        ]
        recommendations.sort(
            key=lambda item: (
                -item["suggested_monthly_limit"],
                item["category"].casefold(),
            )
        )
        return recommendations, average_income

    @staticmethod
    def _recommendation_rationale(
        income_capped: bool,
        cap_reason: str,
        income_available: bool,
    ) -> str:
        rationale = "Based on average spending in the previous three complete months."
        if income_capped:
            rationale += f" Category amounts were proportionally capped to {cap_reason}."
        elif not income_available:
            rationale += " Historical income was unavailable, so these suggestions are not income-capped."
        return rationale

    @staticmethod
    def _records(value: object) -> list[dict]:
        if not isinstance(value, (list, tuple)):
            return []
        records = []
        for item in value:
            if isinstance(item, dict):
                records.append(item)
            elif hasattr(item, "__dict__"):
                records.append(vars(item))
        return records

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
    def _amount(value: object) -> Decimal | None:
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, ValueError, TypeError):
            return None
        if not amount.is_finite() or amount < 0:
            return None
        return amount

    @classmethod
    def _optional_amount(cls, value: object) -> Decimal | None:
        if value is None:
            return None
        amount = cls._amount(value)
        return amount.quantize(_CENT) if amount is not None else None

    @staticmethod
    def _category(value: object) -> str:
        category = " ".join(str(value or "Uncategorized").split())
        return category or "Uncategorized"

    @staticmethod
    def _positive_int(value: object) -> int | None:
        if isinstance(value, int) and not isinstance(value, bool) and value >= 1:
            return value
        return None
