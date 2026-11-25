import json
from datetime import date

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.agents import categorization_agent as categorization_agent_module
from app.agents.categorization_agent import CategorizationAgent
from app.database import Base, get_db
from app.main import app
from app.models import Transaction, User
from app.security import get_current_user
from app.services.categorization import categorize_with_confidence


@pytest.fixture(autouse=True)
def disable_real_gemini_calls(monkeypatch):
    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        lambda description, transaction_type: None,
    )


@pytest.mark.parametrize(
    ("description", "transaction_type", "expected_category"),
    [
        ("Coffee shop breakfast", "expense", "Food"),
        ("Monthly metro pass", "expense", "Transport"),
        ("Amazon electronics order", "expense", "Shopping"),
        ("University course tuition", "expense", "Education"),
        ("Pharmacy prescription", "expense", "Healthcare"),
        ("Monthly salary deposit", "income", "Salary"),
        ("Unknown merchant 4832", "expense", "Uncategorized"),
    ],
)
def test_categorization_agent_categories(
    description: str,
    transaction_type: str,
    expected_category: str,
):
    result = CategorizationAgent().run(
        {"description": description, "type": transaction_type}
    )

    assert result["category"] == expected_category
    assert result["method"] == (
        "rule_based" if expected_category != "Uncategorized" else "fallback"
    )
    assert isinstance(result["confidence"], float)


@pytest.mark.parametrize(
    ("description", "transaction_type", "expected_category"),
    [
        ("Monthly rent payment", "expense", "Housing"),
        ("Netflix subscription", "expense", "Entertainment"),
        ("Electricity bill", "expense", "Bills"),
        ("Freelance project invoice", "income", "Freelance"),
        ("Quarterly dividend", "income", "Investment Income"),
    ],
)
def test_additional_supported_categories(
    description: str,
    transaction_type: str,
    expected_category: str,
):
    result = CategorizationAgent().run(
        {"description": description, "type": transaction_type}
    )

    assert result["category"] == expected_category
    assert result["method"] == "rule_based"


@pytest.mark.parametrize(
    "description",
    ["", "bushel of apples", "Amazonian river trip", "bus fare at a cafe"],
)
def test_empty_weak_or_ambiguous_descriptions_are_uncategorized(
    description: str,
):
    result = CategorizationAgent().run(
        {"description": description, "type": "expense"}
    )

    assert result["category"] == "Uncategorized"
    assert result["confidence"] == 0.0
    assert result["method"] == "fallback"


def test_deterministic_service_marks_conflicting_matches_ambiguous():
    result = categorize_with_confidence("bus fare at a cafe", "expense")

    assert result["category"] == "Uncategorized"
    assert result["method"] == "ambiguous"


def test_high_confidence_rule_match_does_not_call_gemini(monkeypatch):
    def unexpected_call(*args, **kwargs):
        raise AssertionError("Gemini should not be called for a confident rule.")

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        unexpected_call,
    )

    result = CategorizationAgent().run(
        {"description": "Cafe lunch", "type": "expense"}
    )

    assert result["category"] == "Food"
    assert result["method"] == "rule_based"


def test_uncategorized_transaction_invokes_gemini(monkeypatch):
    calls = []

    def mock_gemini(description, transaction_type):
        calls.append((description, transaction_type))
        return json.dumps(
            {
                "category": "Bills",
                "confidence": 0.94,
                "reason": "The transaction appears to be a utility payment.",
            }
        )

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        mock_gemini,
    )

    result = CategorizationAgent().run(
        {"description": "Monthly utility transfer 4821", "type": "expense"}
    )

    assert calls == [("Monthly utility transfer 4821", "expense")]
    assert result["category"] == "Bills"
    assert result["confidence"] == 0.94
    assert result["method"] == "gemini"


def test_gemini_categorizes_ambiguous_description(monkeypatch):
    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        lambda description, transaction_type: json.dumps(
            {
                "category": "Food",
                "confidence": 0.91,
                "reason": "The cafe reference is the best category signal.",
            }
        ),
    )

    result = CategorizationAgent().run(
        {"description": "Bus stop cafe kiosk", "type": "expense"}
    )

    assert result["category"] == "Food"
    assert result["method"] == "gemini"


def test_gemini_receives_only_description_and_transaction_type(monkeypatch):
    calls = []

    def mock_gemini(description, transaction_type):
        calls.append((description, transaction_type))
        return '{"category":"Food","confidence":0.9,"reason":"Cafe purchase"}'

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        mock_gemini,
    )
    CategorizationAgent().run(
        {
            "description": "Unfamiliar kiosk",
            "type": "expense",
            "name": "Private Name",
            "email": "private@example.com",
            "amount": "900.00",
            "financial_history": ["unrelated"],
        }
    )

    assert calls == [("Unfamiliar kiosk", "expense")]


@pytest.mark.parametrize(
    ("response", "expected_reason"),
    [
        (
            '{"category":"Cryptocurrency","confidence":0.99,"reason":"Unknown"}',
            "Gemini returned an unsupported category.",
        ),
        ("not json", "Gemini returned invalid JSON."),
        (
            '{"category":"Food","confidence":1.5,"reason":"Invalid score"}',
            "Gemini returned an invalid confidence score.",
        ),
        (
            '{"category":"Food","confidence":true,"reason":"Invalid score"}',
            "Gemini returned an invalid confidence score.",
        ),
        (
            '{"category":"Food","confidence":0.2,"reason":"Weak match"}',
            "Gemini confidence was below the acceptance threshold.",
        ),
    ],
)
def test_invalid_or_low_confidence_gemini_response_falls_back(
    monkeypatch,
    response: str,
    expected_reason: str,
):
    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        lambda description, transaction_type: response,
    )

    result = CategorizationAgent().run(
        {"description": "Unknown merchant transfer", "type": "expense"}
    )

    assert result["category"] == "Uncategorized"
    assert result["method"] == "fallback"
    assert result["reason"] == expected_reason


@pytest.mark.parametrize(
    ("error", "expected_reason"),
    [
        (TimeoutError(), "Gemini request timed out."),
        (RuntimeError("remote API failure"), "Gemini request failed."),
    ],
)
def test_gemini_timeout_and_api_failure_fall_back(
    monkeypatch,
    error: Exception,
    expected_reason: str,
):
    def fail_request(description, transaction_type):
        raise error

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        fail_request,
    )

    result = CategorizationAgent().run(
        {"description": "Unknown merchant transfer", "type": "expense"}
    )

    assert result["category"] == "Uncategorized"
    assert result["method"] == "fallback"
    assert result["reason"] == expected_reason


@pytest.fixture
def transaction_client():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    test_session = sessionmaker(
        bind=engine,
        autoflush=False,
        expire_on_commit=False,
    )
    Base.metadata.create_all(engine)

    with test_session() as session:
        user = User(
            name="Categorization Test",
            email="categorization@example.com",
            hashed_password="test-hash",
        )
        session.add(user)
        session.commit()

    def override_get_db():
        session = test_session()
        try:
            yield session
        finally:
            session.close()

    def override_current_user():
        return user

    original_overrides = app.dependency_overrides.copy()
    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_current_user] = override_current_user
    try:
        with TestClient(app) as client:
            yield client, test_session, user.id
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(original_overrides)
        Base.metadata.drop_all(engine)
        engine.dispose()


def test_create_transaction_preserves_explicit_category(
    transaction_client,
    monkeypatch,
):
    def unexpected_call(*args, **kwargs):
        raise AssertionError("Explicit categories must bypass Gemini.")

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        unexpected_call,
    )
    client, test_session, user_id = transaction_client
    response = client.post(
        "/api/transactions",
        json={
            "date": date.today().isoformat(),
            "description": "Doctor visit",
            "amount": "25.00",
            "type": "expense",
            "category": "Personal choice",
        },
    )

    assert response.status_code == 201
    assert response.json()["category"] == "Personal choice"
    with test_session() as session:
        stored = session.scalar(
            select(Transaction).where(Transaction.user_id == user_id)
        )
        assert stored is not None
        assert stored.category == "Personal choice"


def test_create_transaction_categorizes_missing_category(transaction_client):
    client, test_session, user_id = transaction_client
    response = client.post(
        "/api/transactions",
        json={
            "date": date.today().isoformat(),
            "description": "Pharmacy prescription",
            "amount": "25.00",
            "type": "expense",
        },
    )

    assert response.status_code == 201
    assert response.json()["category"] == "Healthcare"
    with test_session() as session:
        stored = session.scalar(
            select(Transaction).where(Transaction.user_id == user_id)
        )
        assert stored is not None
        assert stored.category == "Healthcare"
        assert stored.user_id == user_id


def test_create_transaction_categorizes_uncategorized_value(transaction_client):
    client, _, _ = transaction_client
    response = client.post(
        "/api/transactions",
        json={
            "date": date.today().isoformat(),
            "description": "Monthly metro pass",
            "amount": "25.00",
            "type": "expense",
            "category": "Uncategorized",
        },
    )

    assert response.status_code == 201
    assert response.json()["category"] == "Transport"
