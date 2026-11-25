from datetime import date
from decimal import Decimal

from app.agents.orchestrator import AgentOrchestrator
from app.agents.savings_agent import SavingsAgent


def _month_date(months_ago: int) -> date:
    today = date.today()
    month_index = today.year * 12 + today.month - 1 - months_ago
    return date(month_index // 12, month_index % 12 + 1, 15)


def _transactions(
    monthly_values: list[tuple[int, str | None, str | None]],
) -> list[dict]:
    transactions = []
    for months_ago, income, expenses in monthly_values:
        transaction_date = _month_date(months_ago).isoformat()
        if income is not None:
            transactions.append(
                {
                    "date": transaction_date,
                    "type": "income",
                    "amount": income,
                    "category": "Salary",
                }
            )
        if expenses is not None:
            transactions.append(
                {
                    "date": transaction_date,
                    "type": "expense",
                    "amount": expenses,
                    "category": "Food",
                }
            )
    return transactions


def _forecast(transactions: list[dict]) -> dict:
    return SavingsAgent().run(
        {
            "transactions": transactions,
            "analysis": {
                "transaction_count": len(transactions),
                "monthly_income": 0,
                "monthly_expenses": 0,
                "monthly_savings": 0,
                "category_breakdown": {},
            },
        }
    )["next_month_forecast"]


def test_forecast_uses_average_of_three_completed_months():
    transactions = _transactions(
        [
            (3, "1000.00", "400.00"),
            (2, "1100.00", "500.00"),
            (1, "1200.00", "700.00"),
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["forecast_status"] == "available"
    assert forecast["historical_months_used"] == 3
    assert forecast["average_historical_monthly_income"] == Decimal("1100.00")
    assert forecast["average_historical_monthly_expenses"] == Decimal("533.33")
    assert forecast["estimated_next_month_income"] == Decimal("1100.00")
    assert forecast["estimated_next_month_expenses"] == Decimal("533.33")
    assert forecast["estimated_next_month_savings"] == Decimal("566.67")
    assert forecast["estimated_savings_rate"] == Decimal("51.52")


def test_forecast_reports_insufficient_history_without_predicting():
    transactions = _transactions(
        [
            (2, "1000.00", "400.00"),
            (1, "1100.00", "500.00"),
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["forecast_status"] == "insufficient_history"
    assert forecast["historical_months_used"] == 2
    assert forecast["average_historical_monthly_income"] == Decimal("1050.00")
    assert forecast["estimated_next_month_income"] is None
    assert forecast["estimated_next_month_expenses"] is None
    assert forecast["estimated_next_month_savings"] is None
    assert forecast["estimated_savings_rate"] is None
    response = AgentOrchestrator().handle_request(
        "How much money can I save next month?",
        transactions,
    )["response"]
    assert "2 completed historical month(s)" in response
    assert "3 are required" in response
    assert "current incomplete month is excluded" in response


def test_forecast_handles_missing_historical_income():
    transactions = _transactions(
        [
            (3, None, "400.00"),
            (2, None, "500.00"),
            (1, None, "600.00"),
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["forecast_status"] == "missing_income"
    assert forecast["historical_months_used"] == 3
    assert forecast["missing_data"] == ["income"]
    assert forecast["average_historical_monthly_income"] is None
    assert forecast["average_historical_monthly_expenses"] == Decimal("500.00")
    assert forecast["estimated_next_month_savings"] is None


def test_forecast_handles_missing_historical_expenses():
    transactions = _transactions(
        [
            (3, "1000.00", None),
            (2, "1100.00", None),
            (1, "1200.00", None),
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["forecast_status"] == "missing_expenses"
    assert forecast["historical_months_used"] == 3
    assert forecast["missing_data"] == ["expenses"]
    assert forecast["average_historical_monthly_expenses"] is None
    assert forecast["estimated_next_month_income"] is None
    assert forecast["estimated_next_month_savings"] is None


def test_forecast_preserves_negative_savings():
    transactions = _transactions(
        [
            (3, "100.00", "150.00"),
            (2, "100.00", "150.00"),
            (1, "100.00", "150.00"),
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["estimated_next_month_savings"] == Decimal("-50.00")
    assert forecast["estimated_savings_rate"] == Decimal("-50.00")


def test_forecast_excludes_incomplete_current_month():
    transactions = _transactions(
        [
            (3, "1000.00", "400.00"),
            (2, "1000.00", "400.00"),
            (1, "1000.00", "400.00"),
        ]
    )
    transactions.extend(
        [
            {
                "date": date.today().replace(day=1).isoformat(),
                "type": "income",
                "amount": "90000.00",
            },
            {
                "date": date.today().isoformat(),
                "type": "expense",
                "amount": "80000.00",
            },
        ]
    )

    forecast = _forecast(transactions)

    assert forecast["historical_months_used"] == 3
    assert date.today().strftime("%Y-%m") not in forecast["historical_months"]
    assert forecast["estimated_next_month_income"] == Decimal("1000.00")
    assert forecast["estimated_next_month_expenses"] == Decimal("400.00")
    assert forecast["estimated_next_month_savings"] == Decimal("600.00")


def test_orchestrator_routes_next_month_question_to_forecast():
    transactions = _transactions(
        [
            (3, "1000.00", "400.00"),
            (2, "1000.00", "400.00"),
            (1, "1000.00", "400.00"),
        ]
    )

    result = AgentOrchestrator().handle_request(
        "Predict my next month's savings.",
        transactions,
    )

    assert result["agents_invoked"] == ["analysis", "savings", "assistant"]
    assert result["savings"]["next_month_forecast"]["is_available"] is True
    assert "Estimated next-month income is ₹1,000.00" in result["response"]
    assert "expenses are ₹400.00" in result["response"]
    assert "and savings are ₹600.00" in result["response"]
