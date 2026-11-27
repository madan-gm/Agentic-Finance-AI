from decimal import Decimal

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.agents import categorization_agent as categorization_agent_module
from app.database import Base, get_db
from app.main import app
from app.models import Budget, Transaction


@pytest.fixture
def budget_client(monkeypatch):
    def unexpected_gemini_call(*args, **kwargs):
        raise AssertionError("Budget API tests must not make Gemini requests.")

    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        unexpected_gemini_call,
    )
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

    def override_get_db():
        session = test_session()
        try:
            yield session
        finally:
            session.close()

    previous_overrides = app.dependency_overrides.copy()
    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as client:
            yield client, test_session
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(previous_overrides)
        Base.metadata.drop_all(engine)
        engine.dispose()


def _register(client: TestClient, email: str) -> dict[str, str]:
    response = client.post(
        "/api/auth/register",
        json={
            "name": "Budget User",
            "email": email,
            "password": "valid-pass-123",
        },
    )
    assert response.status_code == 201
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def _create_transaction(
    client: TestClient,
    headers: dict[str, str],
    *,
    day: str,
    transaction_type: str,
    amount: str,
    category: str,
) -> None:
    response = client.post(
        "/api/transactions",
        headers=headers,
        json={
            "date": day,
            "description": f"{category} transaction",
            "amount": amount,
            "type": transaction_type,
            "category": category,
        },
    )
    assert response.status_code == 201


def test_budget_create_duplicate_update_tracking_and_confirmation(budget_client):
    client, test_session = budget_client
    owner_headers = _register(client, "budget-owner@example.com")
    _create_transaction(
        client,
        owner_headers,
        day="2026-05-12",
        transaction_type="expense",
        amount="85.00",
        category="Food",
    )
    created = client.post(
        "/api/budgets",
        headers=owner_headers,
        json={"year": 2026, "month": 5, "category": " Food ", "amount": "100.00"},
    )
    assert created.status_code == 201
    budget_id = created.json()["id"]
    assert created.json()["is_approved"] is True
    assert created.json()["is_suggestion"] is False

    duplicate = client.post(
        "/api/budgets",
        headers=owner_headers,
        json={"year": 2026, "month": 5, "category": "food", "amount": "10.00"},
    )
    assert duplicate.status_code == 409

    other_period = client.post(
        "/api/budgets",
        headers=owner_headers,
        json={"year": 2026, "month": 6, "category": "Food", "amount": "150.00"},
    )
    assert other_period.status_code == 201
    june = client.get(
        "/api/budgets?year=2026&month=6",
        headers=owner_headers,
    )
    assert june.status_code == 200
    assert june.json()["budgets"][0]["budget_amount"] == "150.00"

    rejected_change = client.put(
        f"/api/budgets/{budget_id}",
        headers=owner_headers,
        json={"amount": "120.00", "confirm_change": False},
    )
    assert rejected_change.status_code == 409

    updated = client.put(
        f"/api/budgets/{budget_id}",
        headers=owner_headers,
        json={"amount": "120.00", "confirm_change": True},
    )
    assert updated.status_code == 200
    assert updated.json()["amount"] == "120.00"

    overview = client.get(
        "/api/budgets?year=2026&month=5",
        headers=owner_headers,
    )
    assert overview.status_code == 200
    food_budget = overview.json()["budgets"][0]
    assert food_budget["budget_id"] == budget_id
    assert food_budget["actual_spending"] == "85.00"
    assert food_budget["remaining"] == "35.00"
    assert food_budget["utilization_percent"] == "70.83"
    assert food_budget["status"] == "under_limit"
    with test_session() as session:
        stored_budget = session.scalar(select(Budget))
        assert stored_budget is not None
        assert stored_budget.amount == Decimal("120.00")
        assert stored_budget.is_approved is True
        assert session.scalar(select(Transaction).where(Transaction.user_id == stored_budget.user_id))


def test_budget_validation_and_authentication(budget_client):
    client, _ = budget_client
    headers = _register(client, "budget-validation@example.com")
    invalid_amount = client.post(
        "/api/budgets",
        headers=headers,
        json={"year": 2026, "month": 5, "category": "Food", "amount": "0"},
    )
    invalid_month = client.post(
        "/api/budgets",
        headers=headers,
        json={"year": 2026, "month": 13, "category": "Food", "amount": "1.00"},
    )
    assert invalid_amount.status_code == 422
    assert invalid_month.status_code == 422
    assert client.get("/api/budgets?year=2026&month=5").status_code == 401
    assert client.post("/api/budgets/recommendations").status_code == 401


def test_budget_recommendations_are_unapproved_and_user_scoped(budget_client):
    client, test_session = budget_client
    first_user_headers = _register(client, "first-budget@example.com")
    second_user_headers = _register(client, "second-budget@example.com")

    for month in (2, 3, 4):
        _create_transaction(
            client,
            first_user_headers,
            day=f"2026-{month:02d}-10",
            transaction_type="income",
            amount="1200.00",
            category="Salary",
        )
        _create_transaction(
            client,
            first_user_headers,
            day=f"2026-{month:02d}-12",
            transaction_type="expense",
            amount="200.00",
            category="Food",
        )
    _create_transaction(
        client,
        second_user_headers,
        day="2026-04-12",
        transaction_type="expense",
        amount="9000.00",
        category="Food",
    )
    response = client.post(
        "/api/budgets/recommendations",
        headers=first_user_headers,
        json={
            "year": 2026,
            "month": 5,
            "monthly_savings_goal": "1000.00",
        },
    )
    assert response.status_code == 200
    assert response.json()["is_suggestion"] is True
    assert response.json()["is_approved"] is False
    assert response.json()["average_monthly_income"] == "1200.00"
    assert response.json()["recommendations"][0]["category"] == "Food"
    assert response.json()["recommendations"][0]["suggested_monthly_limit"] == "200.00"

    first_user_budgets = client.get(
        "/api/budgets?year=2026&month=5",
        headers=first_user_headers,
    ).json()["budgets"]
    assert first_user_budgets == []
    with test_session() as session:
        assert session.scalar(select(Budget)) is None


def test_users_cannot_read_or_update_each_others_budgets(budget_client):
    client, _ = budget_client
    owner_headers = _register(client, "budget-access-owner@example.com")
    other_headers = _register(client, "budget-access-other@example.com")
    created = client.post(
        "/api/budgets",
        headers=owner_headers,
        json={
            "year": 2026,
            "month": 5,
            "category": "Housing",
            "amount": "900.00",
            "user_id": "00000000-0000-0000-0000-000000000001",
        },
    )
    assert created.status_code == 201
    budget_id = created.json()["id"]

    assert client.get(
        "/api/budgets?year=2026&month=5",
        headers=other_headers,
    ).json()["budgets"] == []
    assert client.put(
        f"/api/budgets/{budget_id}",
        headers=other_headers,
        json={"amount": "1.00", "confirm_change": True},
    ).status_code == 404


def test_recommendation_request_rejects_negative_savings_goal(budget_client):
    client, _ = budget_client
    headers = _register(client, "budget-goal@example.com")
    response = client.post(
        "/api/budgets/recommendations",
        headers=headers,
        json={
            "year": 2026,
            "month": 5,
            "monthly_savings_goal": "-10.00",
        },
    )
    assert response.status_code == 422
