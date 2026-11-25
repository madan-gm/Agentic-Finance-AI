import logging
from types import SimpleNamespace

import pytest

from app.agents import assistant_agent as assistant_agent_module
from app.agents.assistant_agent import AssistantAgent
from app.services import ai_service


class _FakeClient:
    def __init__(self, *, response_text, **kwargs):
        self.options = kwargs
        self.request = None
        self.models = SimpleNamespace(generate_content=self.generate_content)
        self.response_text = response_text

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def generate_content(self, **kwargs):
        self.request = kwargs
        return SimpleNamespace(text=self.response_text)


@pytest.fixture
def gemini_client(monkeypatch):
    clients = []

    def create_client(**kwargs):
        client = _FakeClient(
            response_text="Your Food spending is the main area to review.",
            **kwargs,
        )
        clients.append(client)
        return client

    monkeypatch.setattr(ai_service.settings, "gemini_api_key", "test-only-key")
    monkeypatch.setattr(ai_service.settings, "gemini_model", "test-model")
    monkeypatch.setattr(ai_service.settings, "gemini_timeout_seconds", 60)
    monkeypatch.setattr(ai_service.genai, "Client", create_client)
    return clients


def test_explanation_uses_gemini_and_only_sends_allowlisted_agent_results(
    gemini_client,
):
    context = {
        "analysis": {
            "transaction_count": 3,
            "income_total": 500,
            "expense_total": 120,
            "category_breakdown": {"Food": 120},
            "unusual_expenses": [
                {
                    "description": "private purchase description",
                    "category": "Food",
                    "amount": 90,
                    "date": "2026-11-25",
                    "reason": "An unusual expense.",
                }
            ],
        },
        "budget": {
            "budgets": [
                {
                    "budget_id": "private-budget-id",
                    "category": "Food",
                    "budget_amount": 100,
                    "actual_spending": 120,
                    "status": "exceeded",
                }
            ]
        },
        "savings": {
            "monthly_savings": 380,
            "recommendations": [
                {
                    "category": "Food",
                    "recommendation": "Review discretionary purchases.",
                }
            ],
            "next_month_forecast": {
                "forecast_status": "available",
                "is_available": True,
                "historical_months_used": 3,
                "required_historical_months": 3,
                "average_historical_monthly_income": 1000,
                "average_historical_monthly_expenses": 600,
                "estimated_next_month_income": 1000,
                "estimated_next_month_expenses": 600,
                "estimated_next_month_savings": 400,
                "estimated_savings_rate": 40,
                "private_field": "must not be forwarded",
            },
        },
        "monitoring": {
            "alerts": [
                {
                    "type": "unusual_expense",
                    "category": "Food",
                    "description": "private transaction record",
                    "date": "2026-11-25",
                    "reason": "A high expense was recorded.",
                }
            ]
        },
        "transactions": [{"description": "raw transaction must not be sent"}],
        "email": "private@example.test",
        "jwt": "private-jwt-value",
    }

    explanation = ai_service.generate_explanation(
        "How can I reduce expenses?", context
    )

    assert explanation == "Your Food spending is the main area to review."
    assert len(gemini_client) == 1
    client = gemini_client[0]
    request_text = client.request["contents"]
    assert client.request["model"] == "test-model"
    assert client.options["http_options"].timeout == 60_000
    assert client.options["http_options"].timeout == 60_000
    assert "private purchase description" not in request_text
    assert "private transaction record" not in request_text
    assert "raw transaction must not be sent" not in request_text
    assert "private-budget-id" not in request_text
    assert "private@example.test" not in request_text
    assert "private-jwt-value" not in request_text
    assert '"estimated_next_month_savings": 400' in request_text
    assert "must not be forwarded" not in request_text
    assert '"Food": 120' in request_text


def test_assistant_integrates_gemini_and_appends_deterministic_answer(
    monkeypatch,
    caplog,
):
    caplog.set_level(logging.INFO, logger="app.agents.assistant_agent")
    client = _FakeClient(
        response_text="Food is the largest recorded category to review."
    )
    monkeypatch.setattr(ai_service.settings, "gemini_api_key", "test-only-key")
    monkeypatch.setattr(ai_service.genai, "Client", lambda **_kwargs: client)
    monkeypatch.setattr(
        assistant_agent_module,
        "generate_explanation",
        ai_service.generate_explanation,
    )

    result = AssistantAgent().run(
        {
            "message": "What is my highest spending category?",
            "analysis": {
                "transaction_count": 1,
                "highest_spending_category": "Food",
                "category_breakdown": {"Food": 25.0},
            },
        }
    )

    assert result["answer"].startswith(
        "Food is the largest recorded category to review."
    )
    assert "₹25.00" in result["answer"]
    assert "GEMINI STATUS: Explanation generated successfully." in caplog.text
    assert "test-only-key" not in caplog.text


@pytest.mark.parametrize(
    "response",
    [
        "",
        "Your expenses are ₹120.",
        "You spent 120 dollars.",
        "Your spending is twenty dollars.",
    ],
)
def test_empty_or_numerically_unbounded_explanations_are_rejected(
    monkeypatch,
    response,
):
    client = _FakeClient(response_text=response)
    monkeypatch.setattr(ai_service.settings, "gemini_api_key", "test-only-key")
    monkeypatch.setattr(ai_service.genai, "Client", lambda **_kwargs: client)

    with pytest.raises(ValueError):
        ai_service.generate_explanation(
            "Analyze my expenses.",
            {"analysis": {"expense_total": 120}},
        )


def test_credentials_in_question_are_not_sent_to_gemini(monkeypatch):
    def unexpected_call(**_kwargs):
        raise AssertionError("Gemini must not receive credential-like input.")

    monkeypatch.setattr(ai_service.settings, "gemini_api_key", "test-only-key")
    monkeypatch.setattr(ai_service.genai, "Client", unexpected_call)

    with pytest.raises(ValueError, match="credential-like"):
        ai_service.generate_explanation(
            "Analyze expenses; my password is private-value.",
            {"analysis": {"expense_total": 120}},
        )


def test_missing_api_key_fails_without_calling_gemini(monkeypatch):
    def unexpected_call(**_kwargs):
        raise AssertionError("Gemini must not be called without an API key.")

    monkeypatch.setattr(ai_service.settings, "gemini_api_key", "")
    monkeypatch.setattr(ai_service.genai, "Client", unexpected_call)

    with pytest.raises(RuntimeError, match="not configured"):
        ai_service.generate_explanation(
            "Analyze expenses.",
            {"analysis": {"expense_total": 120}},
        )
