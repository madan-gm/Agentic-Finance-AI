from collections import defaultdict
from datetime import date, datetime, timedelta
from decimal import Decimal, InvalidOperation

from app.agents.base_agent import BaseAgent

_ZERO = Decimal("0.00")


class AnalysisAgent(BaseAgent):
    name = "analysis"

    def run(self, context: dict) -> dict:
        transactions = context.get("transactions", [])
        if not isinstance(transactions, (list, tuple)):
            transactions = []

        income = _ZERO
        expenses = _ZERO
        category_totals: dict[str, Decimal] = defaultdict(lambda: _ZERO)
        daily_totals: dict[str, Decimal] = defaultdict(lambda: _ZERO)
        monthly_totals: dict[str, dict[str, Decimal]] = defaultdict(
            lambda: {"income": _ZERO, "expenses": _ZERO}
        )
        monthly_category_totals: dict[str, dict[str, Decimal]] = defaultdict(
            lambda: defaultdict(lambda: _ZERO)
        )
        valid_transactions = []

        for transaction in transactions:
            if not isinstance(transaction, dict):
                continue
            transaction_type = transaction.get("type")
            if transaction_type not in ("income", "expense"):
                continue

            amount = self._parse_amount(transaction.get("amount"))
            if amount is None or amount <= 0:
                continue

            transaction_date = self._parse_date(transaction.get("date"))
            valid_transactions.append(
                {
                    **transaction,
                    "amount": amount,
                    "parsed_date": transaction_date,
                }
            )
            if transaction_type == "income":
                income += amount
            else:
                expenses += amount
                category = self._category(transaction.get("category"))
                category_totals[category] += amount

            if transaction_date is not None:
                month_key = transaction_date.strftime("%Y-%m")
                if transaction_type == "income":
                    monthly_totals[month_key]["income"] += amount
                else:
                    monthly_totals[month_key]["expenses"] += amount
                    daily_totals[transaction_date.isoformat()] += amount
                    monthly_category_totals[month_key][
                        self._category(transaction.get("category"))
                    ] += amount

        net_balance = income - expenses
        savings_rate = (
            (net_balance / income) * 100 if income > 0 else Decimal("0")
        )
        highest_category = (
            max(category_totals, key=category_totals.get)
            if category_totals
            else None
        )
        expense_transactions = [
            item for item in valid_transactions if item["type"] == "expense"
        ]
        average_expense = (
            expenses / len(expense_transactions)
            if expense_transactions
            else _ZERO
        )

        today = date.today()
        week_start = today - timedelta(days=today.weekday())
        month_start = today.replace(day=1)
        weekly_expenses = _ZERO
        current_month_expenses = _ZERO
        current_month_income = _ZERO
        for transaction in valid_transactions:
            transaction_date = transaction["parsed_date"]
            if transaction_date is None:
                continue
            amount = transaction["amount"]
            if transaction["type"] == "expense":
                if week_start <= transaction_date <= today:
                    weekly_expenses += amount
                if (
                    transaction_date.year == today.year
                    and transaction_date.month == today.month
                    and transaction_date <= today
                ):
                    current_month_expenses += amount
            elif transaction_date >= month_start and transaction_date <= today:
                current_month_income += amount

        unusual_expenses = self._detect_unusual_expenses(valid_transactions)
        net_monthly_savings = current_month_income - current_month_expenses
        monthly_savings_rate = (
            net_monthly_savings / current_month_income * 100
            if current_month_income > 0
            else Decimal("0")
        )

        return {
            "agent": self.name,
            "transaction_count": len(valid_transactions),
            "income_total": float(income),
            "expense_total": float(expenses),
            "net_balance": float(net_balance),
            "savings_rate": round(float(savings_rate), 2),
            "average_expense": float(average_expense),
            "category_breakdown": {
                category: float(amount)
                for category, amount in sorted(
                    category_totals.items(),
                    key=lambda item: (-item[1], item[0].casefold()),
                )
            },
            "highest_spending_category": highest_category,
            "weekly_expenses": float(weekly_expenses),
            "monthly_expenses": float(current_month_expenses),
            "monthly_income": float(current_month_income),
            "monthly_savings": float(net_monthly_savings),
            "monthly_savings_rate": round(float(monthly_savings_rate), 2),
            "daily_expenses": {
                day: float(amount)
                for day, amount in sorted(daily_totals.items())
            },
            "monthly_expense_summaries": {
                month: {
                    "income": float(totals["income"]),
                    "expenses": float(totals["expenses"]),
                    "savings": float(totals["income"] - totals["expenses"]),
                }
                for month, totals in sorted(monthly_totals.items())
            },
            "monthly_category_breakdowns": {
                month: {
                    category: float(amount)
                    for category, amount in sorted(
                        categories.items(),
                        key=lambda item: (-item[1], item[0].casefold()),
                    )
                }
                for month, categories in sorted(monthly_category_totals.items())
            },
            "unusual_expenses": unusual_expenses,
        }

    @staticmethod
    def _parse_amount(value: object) -> Decimal | None:
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, ValueError, TypeError):
            return None
        if not amount.is_finite() or amount < 0:
            return None
        return amount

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
    def _category(value: object) -> str:
        category = " ".join(str(value or "Uncategorized").split())
        return category or "Uncategorized"

    @classmethod
    def _detect_unusual_expenses(cls, transactions: list[dict]) -> list[dict]:
        expenses = [
            transaction
            for transaction in transactions
            if transaction["type"] == "expense"
        ]
        if len(expenses) < 4:
            return []

        ordered_amounts = sorted(item["amount"] for item in expenses)
        median = cls._median(ordered_amounts)
        deviations = sorted(abs(amount - median) for amount in ordered_amounts)
        median_deviation = cls._median(deviations)
        threshold = (
            median + (Decimal("3") * median_deviation)
            if median_deviation > 0
            else median * Decimal("3")
        )
        if threshold <= median:
            return []

        unusual = []
        for transaction in expenses:
            amount = transaction["amount"]
            if amount > threshold:
                unusual.append(
                    {
                        "description": str(transaction.get("description") or ""),
                        "amount": float(amount),
                        "category": cls._category(transaction.get("category")),
                        "date": (
                            transaction["parsed_date"].isoformat()
                            if transaction["parsed_date"]
                            else None
                        ),
                        "reason": (
                            "Expense is more than three median deviations above "
                            "the typical expense amount."
                            if median_deviation > 0
                            else "Expense is more than three times the median expense."
                        ),
                    }
                )
        return unusual

    @staticmethod
    def _median(values: list[Decimal]) -> Decimal:
        middle = len(values) // 2
        if len(values) % 2:
            return values[middle]
        return (values[middle - 1] + values[middle]) / Decimal("2")
