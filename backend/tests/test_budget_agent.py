from datetime import date
from decimal import Decimal

from app.agents.budget_agent import BudgetAgent
from app.agents.orchestrator import AgentOrchestrator


def test_tracking_calculates_remaining_utilization_and_exceeded_warning():
    result = BudgetAgent().run(
        {
            "year": 2026,
            "month": 5,
            "budgets": [
                {"category": "Food", "amount": Decimal("100.00"), "is_approved": True},
                {"category": "Transport", "amount": Decimal("50.00"), "is_approved": True},
            ],
            "transactions": [
                {
                    "date": date(2026, 5, 3),
                    "type": "expense",
                    "category": "Food",
                    "amount": Decimal("85.00"),
                },
                {
                    "date": date(2026, 5, 4),
                    "type": "expense",
                    "category": "Transport",
                    "amount": Decimal("60.00"),
                },
                {
                    "date": date(2026, 4, 30),
                    "type": "expense",
                    "category": "Food",
                    "amount": Decimal("900.00"),
                },
                {
                    "date": date(2026, 5, 5),
                    "type": "income",
                    "category": "Salary",
                    "amount": Decimal("5000.00"),
                },
            ],
        }
    )

    tracking = {entry["category"]: entry for entry in result["budgets"]}
    assert tracking["Food"]["actual_spending"] == Decimal("85.00")
    assert tracking["Food"]["remaining"] == Decimal("15.00")
    assert tracking["Food"]["utilization_percent"] == Decimal("85.00")
    assert tracking["Food"]["status"] == "approaching"
    assert tracking["Transport"]["remaining"] == Decimal("-10.00")
    assert tracking["Transport"]["status"] == "exceeded"
    assert [warning["category"] for warning in result["warnings"]] == [
        "Food",
        "Transport",
    ]


def test_tracking_identifies_unbudgeted_spending_and_ignores_invalid_rows():
    result = BudgetAgent().run(
        {
            "year": 2026,
            "month": 5,
            "transactions": [
                {
                    "date": "2026-05-01",
                    "type": "expense",
                    "category": "Books",
                    "amount": "25.50",
                },
                {
                    "date": "2026-05-02",
                    "type": "expense",
                    "category": "Invalid",
                    "amount": "NaN",
                },
                {
                    "date": "invalid",
                    "type": "expense",
                    "category": "Invalid",
                    "amount": "5.00",
                },
            ],
        }
    )

    assert result["budgets"] == [
        {
            "category": "Books",
            "budget_id": None,
            "budget_amount": None,
            "actual_spending": Decimal("25.50"),
            "remaining": None,
            "utilization_percent": None,
            "status": "unbudgeted",
            "is_approved": False,
            "is_suggestion": False,
        }
    ]
    assert result["warnings"] == []


def test_recommendations_use_history_and_savings_goal_as_a_cap():
    transactions = []
    for month in (2, 3, 4):
        transactions.extend(
            [
                {
                    "date": date(2026, month, 5),
                    "type": "income",
                    "amount": Decimal("1200.00"),
                },
                {
                    "date": date(2026, month, 10),
                    "type": "expense",
                    "category": "Food",
                    "amount": Decimal("200.00"),
                },
                {
                    "date": date(2026, month, 15),
                    "type": "expense",
                    "category": "Transport",
                    "amount": Decimal("100.00"),
                },
            ]
        )
    transactions.append(
        {
            "date": date(2026, 1, 10),
            "type": "expense",
            "category": "Shopping",
            "amount": Decimal("999.00"),
        }
    )

    result = BudgetAgent().run(
        {
            "year": 2026,
            "month": 5,
            "transactions": transactions,
            "monthly_savings_goal": Decimal("1000.00"),
            "recommend": True,
        }
    )

    recommendations = {
        item["category"]: item for item in result["recommendations"]
    }
    assert result["average_monthly_income"] == Decimal("1200.00")
    assert result["is_suggestion"] is True
    assert result["is_approved"] is False
    assert set(recommendations) == {"Food", "Transport"}
    assert sum(
        (item["suggested_monthly_limit"] for item in recommendations.values()),
        Decimal("0.00"),
    ) <= Decimal("200.00")
    assert recommendations["Food"]["average_monthly_spending"] == Decimal("200.00")
    assert "capped" in recommendations["Food"]["rationale"]


def test_recommendations_without_history_are_empty_and_valid():
    result = BudgetAgent().run(
        {"year": 2026, "month": 5, "transactions": [], "recommend": True}
    )

    assert result["recommendations"] == []
    assert result["average_monthly_income"] == Decimal("0.00")
    assert result["is_suggestion"] is True
    assert result["is_approved"] is False


def test_savings_goal_is_not_applied_without_historical_income():
    result = BudgetAgent().run(
        {
            "year": 2026,
            "month": 5,
            "transactions": [
                {
                    "date": date(2026, 3, 10),
                    "type": "expense",
                    "category": "Food",
                    "amount": Decimal("90.00"),
                }
            ],
            "monthly_savings_goal": Decimal("500.00"),
            "recommend": True,
        }
    )

    assert result["recommendations"][0]["suggested_monthly_limit"] == Decimal("30.00")
    assert "not income-capped" in result["recommendations"][0]["rationale"]


def test_recommendations_never_exceed_known_monthly_income_without_goal():
    transactions = []
    for month in (2, 3, 4):
        transactions.extend(
            [
                {
                    "date": date(2026, month, 5),
                    "type": "income",
                    "amount": Decimal("100.00"),
                },
                {
                    "date": date(2026, month, 10),
                    "type": "expense",
                    "category": "Food",
                    "amount": Decimal("80.00"),
                },
                {
                    "date": date(2026, month, 11),
                    "type": "expense",
                    "category": "Housing",
                    "amount": Decimal("80.00"),
                },
            ]
        )

    result = BudgetAgent().run(
        {
            "year": 2026,
            "month": 5,
            "transactions": transactions,
            "recommend": True,
        }
    )

    assert sum(
        (item["suggested_monthly_limit"] for item in result["recommendations"]),
        Decimal("0.00"),
    ) <= Decimal("100.00")
    assert "average monthly income" in result["recommendations"][0]["rationale"]


def test_orchestrator_invokes_budget_agent_with_analysis_results():
    today = date.today()
    transactions = []
    current_month_index = today.year * 12 + today.month - 1
    for offset in (3, 2, 1):
        prior_index = current_month_index - offset
        year, month = divmod(prior_index, 12)
        month += 1
        transactions.extend(
            [
                {
                    "date": date(year, month, 5).isoformat(),
                    "type": "income",
                    "amount": "3000.00",
                    "category": "Salary",
                },
                {
                    "date": date(year, month, 10).isoformat(),
                    "type": "expense",
                    "amount": "500.00",
                    "category": "Food",
                },
            ]
        )
    result = AgentOrchestrator().handle_request(
        "Plan a budget",
        transactions,
    )

    assert result["agents_invoked"] == ["analysis", "budget", "assistant"]
    assert result["budget"]["analysis_summary"]["transaction_count"] == 6
    assert result["budget"]["analysis_summary"]["highest_spending_category"] == "Food"
    assert result["budget"]["is_suggestion"] is True
    assert "suggestions only" in result["response"]
