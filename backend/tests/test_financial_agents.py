import logging
from datetime import date
from decimal import Decimal

from app.agents import assistant_agent as assistant_agent_module
from app.agents.analysis_agent import AnalysisAgent
from app.agents.assistant_agent import AssistantAgent
from app.agents.monitoring_agent import MonitoringAgent
from app.agents.orchestrator import AgentOrchestrator
from app.agents.savings_agent import SavingsAgent


def test_analysis_returns_decimal_based_daily_monthly_and_overall_summaries():
    today = date.today()
    result = AnalysisAgent().run(
        {
            "transactions": [
                {
                    "type": "income",
                    "amount": "1000.10",
                    "date": today.isoformat(),
                    "category": "Salary",
                },
                {
                    "type": "expense",
                    "amount": "100.05",
                    "date": today.isoformat(),
                    "category": "Food",
                },
                {
                    "type": "expense",
                    "amount": "50.05",
                    "date": today.isoformat(),
                    "category": "Food",
                },
                {
                    "type": "expense",
                    "amount": "not-an-amount",
                    "date": today.isoformat(),
                    "category": "Other",
                },
                {
                    "type": "expense",
                    "amount": "20.00",
                    "date": "invalid-date",
                    "category": "Transport",
                },
                {
                    "type": "transfer",
                    "amount": "500.00",
                    "date": today.isoformat(),
                    "category": "Other",
                },
                None,
            ]
        }
    )
    month_key = today.strftime("%Y-%m")

    assert result["income_total"] == 1000.1
    assert result["expense_total"] == 170.1
    assert result["net_balance"] == 830.0
    assert result["savings_rate"] == 82.99
    assert result["category_breakdown"]["Food"] == 150.1
    assert result["highest_spending_category"] == "Food"
    assert result["daily_expenses"][today.isoformat()] == 150.1
    assert result["monthly_expense_summaries"][month_key] == {
        "income": 1000.1,
        "expenses": 150.1,
        "savings": 850.0,
    }
    assert result["monthly_savings"] == 850.0
    assert result["monthly_category_breakdowns"][month_key] == {"Food": 150.1}


def test_analysis_detects_extreme_expense_and_handles_invalid_collection():
    result = AnalysisAgent().run(
        {
            "transactions": [
                {"type": "expense", "amount": "10", "description": "A"},
                {"type": "expense", "amount": "10", "description": "B"},
                {"type": "expense", "amount": "10", "description": "C"},
                {
                    "type": "expense",
                    "amount": "100",
                    "description": "Large purchase",
                    "category": "Shopping",
                },
            ]
        }
    )
    assert len(result["unusual_expenses"]) == 1
    assert result["unusual_expenses"][0]["description"] == "Large purchase"
    assert "three times the median" in result["unusual_expenses"][0]["reason"]

    empty = AnalysisAgent().run({"transactions": "not-a-list"})
    assert empty["transaction_count"] == 0
    assert empty["income_total"] == 0
    assert empty["expense_total"] == 0
    assert empty["highest_spending_category"] is None


def test_savings_agent_reports_current_month_and_practical_category_advice():
    result = SavingsAgent().run(
        {
            "analysis": {
                "transaction_count": 4,
                "monthly_income": 1000.0,
                "monthly_expenses": 600.0,
                "monthly_savings": 400.0,
                "monthly_category_breakdowns": {
                    date.today().strftime("%Y-%m"): {
                        "Food": 350.0,
                        "Transport": 250.0,
                    }
                },
                "category_breakdown": {"Other": 10000.0},
            },
            "budget": {
                "warnings": [
                    {
                        "category": "Food",
                        "status": "approaching",
                    }
                ]
            },
            "monthly_savings_goal": Decimal("500.00"),
        }
    )

    assert result["monthly_savings"] == Decimal("400.0")
    assert result["savings_rate"] == Decimal("40.00")
    assert result["savings_goal_status"] == "not_met"
    assert result["recommendations"][0]["category"] == "Food"
    assert "approved budget" in result["recommendations"][0]["reason"]


def test_savings_agent_handles_missing_and_invalid_values():
    result = SavingsAgent().run(
        {
            "analysis": {
                "transaction_count": 0,
                "monthly_income": "NaN",
                "monthly_expenses": None,
                "monthly_savings": "-Infinity",
                "category_breakdown": {},
            },
            "monthly_savings_goal": "-5",
        }
    )
    assert result["monthly_income"] == Decimal("0.00")
    assert result["monthly_expenses"] == Decimal("0.00")
    assert result["monthly_savings"] == Decimal("0.00")
    assert result["savings_rate"] is None
    assert result["monthly_savings_goal"] is None
    assert result["recommendations"] == []


def test_monitoring_deduplicates_repeated_and_budget_alerts():
    transactions = [
        {
            "type": "expense",
            "amount": "12.50",
            "description": "Coffee Shop",
            "category": "Food",
        },
        {
            "type": "expense",
            "amount": "12.50",
            "description": " coffee   shop ",
            "category": "Food",
        },
        {
            "type": "expense",
            "amount": "12.50",
            "description": "Coffee Shop",
            "category": "Food",
        },
    ]
    result = MonitoringAgent().run(
        {
            "transactions": transactions,
            "analysis": {
                "unusual_expenses": [
                    {
                        "description": "Big",
                        "category": "Shopping",
                        "amount": 500.0,
                        "reason": "Outlier",
                    },
                    {
                        "description": "Big",
                        "category": "Shopping",
                        "amount": 500.0,
                        "reason": "Duplicate outlier",
                    },
                ]
            },
            "budget": {
                "warnings": [
                    {
                        "category": "Food",
                        "status": "exceeded",
                        "message": "Over limit",
                        "budget_amount": Decimal("20"),
                        "actual_spending": Decimal("37.5"),
                        "utilization_percent": Decimal("187.5"),
                    },
                    {
                        "category": "Food",
                        "status": "exceeded",
                        "message": "Duplicate warning",
                    },
                ]
            },
        }
    )

    assert result["alert_count"] == 4
    assert [alert["type"] for alert in result["alerts"]].count("unusual_expense") == 1
    assert [alert["type"] for alert in result["alerts"]].count("budget_limit") == 1
    repeated = [
        alert for alert in result["alerts"]
        if alert["type"] == "repeated_spending"
    ]
    assert len(repeated) == 1
    assert repeated[0]["occurrences"] == 3


def test_orchestrator_routes_specific_intents_and_returns_only_relevant_agents():
    orchestrator = AgentOrchestrator()
    data = [
        {
            "type": "expense",
            "amount": "20.00",
            "date": date.today().isoformat(),
            "category": "Food",
            "description": "Meal",
        }
    ]

    greeting = orchestrator.handle_request("Hello", data)
    assert greeting["agents_invoked"] == ["assistant"]
    assert greeting["analysis"] is None

    highest = orchestrator.handle_request(
        "What is my highest spending category?",
        data,
    )
    assert highest["agents_invoked"] == ["analysis", "assistant"]
    assert highest["analysis"]["highest_spending_category"] == "Food"
    assert "Food" in highest["response"]

    savings = orchestrator.handle_request("How much did I save this month?", data)
    assert savings["agents_invoked"] == ["analysis", "savings", "assistant"]
    assert "No current-month income" in savings["response"]

    budget = orchestrator.handle_request(
        "Which categories are exceeding their budget?",
        data,
        budgets=[{"category": "Food", "amount": "10.00"}],
    )
    assert budget["agents_invoked"] == [
        "analysis",
        "budget",
        "monitoring",
        "assistant",
    ]
    assert budget["budget"]["warnings"][0]["status"] == "exceeded"
    assert "exceeded their approved budgets" in budget["response"]


def test_orchestrator_handles_agent_failure_without_exposing_exception():
    orchestrator = AgentOrchestrator()

    def fail(_context):
        raise RuntimeError("Contains private transaction payload")

    orchestrator.analysis.run = fail
    result = orchestrator.handle_request("Analyze my spending", [])

    assert result["agents_invoked"] == ["analysis", "assistant"]
    assert result["analysis"] is None
    assert result["agent_errors"] == ["analysis"]
    assert "temporarily unavailable" in result["response"]
    assert "private transaction payload" not in str(result)


def test_assistant_explains_unavailable_data_instead_of_fabricating():
    result = AssistantAgent().run(
        {
            "message": "How can I reduce expenses?",
            "analysis": {
                "transaction_count": 0,
                "monthly_income": 0,
                "monthly_expenses": 0,
                "monthly_savings": 0,
                "category_breakdown": {},
            },
            "savings": {
                "data_available": False,
                "monthly_income": 0,
                "monthly_expenses": 0,
                "monthly_savings": 0,
                "recommendations": [],
            },
        }
    )
    assert "no valid recorded transactions" in result["answer"]


def test_assistant_adds_gemini_explanation_but_keeps_deterministic_amounts(
    monkeypatch,
):
    received = []

    def explain(question, financial_context):
        received.append((question, financial_context))
        return "Food is the largest recorded expense category to review."

    monkeypatch.setattr(assistant_agent_module, "generate_explanation", explain)
    result = AssistantAgent().run(
        {
            "message": "What is my highest spending category?",
            "analysis": {
                "transaction_count": 2,
                "highest_spending_category": "Food",
                "category_breakdown": {"Food": 350.0},
            },
            "transactions": [
                {"description": "private transaction record"},
            ],
            "email": "private@example.test",
        }
    )

    assert received == [
        (
            "What is my highest spending category?",
            {
                "analysis": {
                    "transaction_count": 2,
                    "highest_spending_category": "Food",
                    "category_breakdown": {"Food": 350.0},
                }
            },
        )
    ]
    assert result["answer"].startswith(
        "Food is the largest recorded expense category to review."
    )
    assert "₹350.00" in result["answer"]
    assert "private transaction record" not in result["answer"]
    assert "private@example.test" not in result["answer"]


def test_assistant_uses_deterministic_answer_when_gemini_times_out(
    monkeypatch,
    caplog,
):
    caplog.set_level(logging.WARNING, logger="app.agents.assistant_agent")

    def timeout(_question, _financial_context):
        raise TimeoutError("private provider details")

    monkeypatch.setattr(assistant_agent_module, "generate_explanation", timeout)
    result = AssistantAgent().run(
        {
            "message": "What is my highest spending category?",
            "analysis": {
                "transaction_count": 1,
                "highest_spending_category": "Transport",
                "category_breakdown": {"Transport": 45.0},
            },
        }
    )

    assert "Transport" in result["answer"]
    assert "₹45.00" in result["answer"]
    assert "private provider details" not in result["answer"]
    assert "GEMINI STATUS: Deterministic fallback used." in caplog.text
    assert "Error type: TimeoutError" in caplog.text
    assert "private provider details" not in caplog.text


def test_assistant_falls_back_when_gemini_is_empty_or_unavailable(
    monkeypatch,
    caplog,
):
    caplog.set_level(logging.WARNING, logger="app.agents.assistant_agent")
    context = {
        "message": "What is my highest spending category?",
        "analysis": {
            "transaction_count": 1,
            "highest_spending_category": "Food",
            "category_breakdown": {"Food": 25.0},
        },
    }

    monkeypatch.setattr(
        assistant_agent_module,
        "generate_explanation",
        lambda *_args, **_kwargs: "",
    )
    empty_result = AssistantAgent().run(context)
    assert "Food" in empty_result["answer"]
    assert "₹25.00" in empty_result["answer"]
    assert "ValueError" in caplog.text

    def provider_failure(*_args, **_kwargs):
        raise RuntimeError("private API key or provider details")

    monkeypatch.setattr(
        assistant_agent_module,
        "generate_explanation",
        provider_failure,
    )
    unavailable_result = AssistantAgent().run(context)
    assert "Food" in unavailable_result["answer"]
    assert "₹25.00" in unavailable_result["answer"]
    assert "private API key" not in unavailable_result["answer"]
    assert "RuntimeError" in caplog.text
    assert "private API key or provider details" not in caplog.text


def test_assistant_does_not_send_credential_like_question_to_gemini(monkeypatch):
    def unexpected_call(*_args, **_kwargs):
        raise AssertionError("Credential-like questions must not be sent.")

    monkeypatch.setattr(
        assistant_agent_module,
        "generate_explanation",
        unexpected_call,
    )
    result = AssistantAgent().run(
        {
            "message": "Analyze my spending; my password is private-value.",
            "analysis": {
                "transaction_count": 1,
                "income_total": 100.0,
                "expense_total": 20.0,
                "net_balance": 80.0,
                "savings_rate": 80.0,
            },
        }
    )

    assert "income is ₹100.00" in result["answer"]
    assert "private-value" not in result["answer"]
