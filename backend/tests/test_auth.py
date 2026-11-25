from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from uuid import UUID

import jwt
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.agents import assistant_agent as assistant_agent_module
from app.database import Base, get_db
from app.config import settings
from app.main import app
from app.models import Budget, Transaction, User
from app.security import verify_password

engine = create_engine(
    "sqlite://",
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestSession = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


@pytest.fixture
def client():
    Base.metadata.create_all(engine)

    def override_get_db():
        session = TestSession()
        try:
            yield session
        finally:
            session.close()

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(engine)


def register(client: TestClient, email: str) -> dict:
    response = client.post(
        "/api/auth/register",
        json={
            "name": "Test User",
            "email": email,
            "password": "valid-pass-123",
        },
    )
    assert response.status_code == 201
    return response.json()


def auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_registration_login_and_me(client: TestClient):
    registration = register(client, "Owner@Example.com")
    assert registration["user"]["email"] == "owner@example.com"
    assert registration["user"]["name"] == "Test User"
    assert "hashed_password" not in registration["user"]
    with TestSession() as session:
        stored_user = session.scalar(select(User))
        assert stored_user is not None
        assert stored_user.hashed_password != "valid-pass-123"

    login = client.post(
        "/api/auth/login",
        json={"email": "OWNER@example.com", "password": "valid-pass-123"},
    )
    assert login.status_code == 200
    profile = client.get(
        "/api/auth/me", headers=auth_headers(login.json()["access_token"])
    )
    assert profile.status_code == 200
    assert profile.json()["id"] == registration["user"]["id"]
    assert profile.json()["name"] == "Test User"
    assert "hashed_password" not in profile.json()

    assert client.post(
        "/api/auth/login",
        json={"email": "owner@example.com", "password": "incorrect-password"},
    ).status_code == 401
    assert client.post(
        "/api/auth/register",
        json={
            "name": "Duplicate",
            "email": "owner@example.com",
            "password": "valid-pass-123",
        },
    ).status_code == 409


def test_transaction_and_assistant_data_are_owner_scoped(
    client: TestClient,
    monkeypatch,
):
    gemini_contexts = []

    def capture_gemini_context(question, financial_context):
        gemini_contexts.append(financial_context)
        return "The recorded budget results provide the relevant context."

    monkeypatch.setattr(
        assistant_agent_module,
        "generate_explanation",
        capture_gemini_context,
    )
    first = register(client, "first@example.com")
    second = register(client, "second@example.com")
    first_headers = auth_headers(first["access_token"])
    second_headers = auth_headers(second["access_token"])

    created = client.post(
        "/api/transactions",
        headers=first_headers,
        json={
            "date": date.today().isoformat(),
            "description": "First user's rent",
            "amount": "125.00",
            "type": "expense",
            "user_id": second["user"]["id"],
        },
    )
    assert created.status_code == 201
    transaction_id = created.json()["id"]

    # Legacy ownerless rows must never become visible to newly registered users.
    with TestSession() as session:
        session.add(
            Transaction(
                date=date.today(),
                description="Legacy transaction",
                amount=Decimal("999.00"),
                type="expense",
                category="Uncategorized",
                user_id=None,
            )
        )
        current_date = date.today()
        session.add_all(
            [
                Budget(
                    user_id=UUID(first["user"]["id"]),
                    year=current_date.year,
                    month=current_date.month,
                    category="Housing",
                    amount=Decimal("100.00"),
                    is_approved=True,
                ),
                Budget(
                    user_id=UUID(second["user"]["id"]),
                    year=current_date.year,
                    month=current_date.month,
                    category="Housing",
                    amount=Decimal("1000.00"),
                    is_approved=True,
                ),
            ]
        )
        session.commit()

    assert [item["description"] for item in client.get(
        "/api/transactions", headers=first_headers
    ).json()] == ["First user's rent"]
    assert client.get("/api/transactions", headers=second_headers).json() == []
    first_budget_answer = client.post(
        "/api/assistant/ask",
        headers=first_headers,
        json={"message": "Which categories are exceeding their budget?"},
    ).json()
    second_budget_answer = client.post(
        "/api/assistant/ask",
        headers=second_headers,
        json={"message": "Which categories are exceeding their budget?"},
    ).json()
    assert first_budget_answer["analysis"]["transaction_count"] == 1
    assert first_budget_answer["budget"]["warnings"][0]["category"] == "Housing"
    assert "₹100.00" in first_budget_answer["response"]
    assert second_budget_answer["analysis"]["transaction_count"] == 0
    assert "₹100.00" not in second_budget_answer["response"]
    assert second_budget_answer["budget"]["warnings"] == []
    assert len(gemini_contexts) == 2
    assert gemini_contexts[0]["analysis"]["transaction_count"] == 1
    assert gemini_contexts[1]["analysis"]["transaction_count"] == 0
    assert all("transactions" not in context for context in gemini_contexts)
    assert "First user's rent" not in str(gemini_contexts)
    assert "Legacy transaction" not in str(gemini_contexts)
    assert client.delete(
        f"/api/transactions/{transaction_id}", headers=second_headers
    ).status_code == 404
    assert client.delete(
        f"/api/transactions/{transaction_id}", headers=first_headers
    ).status_code == 200


def test_protected_endpoints_reject_missing_or_invalid_tokens(client: TestClient):
    assert client.get("/api/transactions").status_code == 401
    assert client.post(
        "/api/transactions",
        json={
            "date": date.today().isoformat(),
            "description": "Unowned",
            "amount": "1.00",
            "type": "expense",
        },
    ).status_code == 401
    assert client.delete(
        "/api/transactions/00000000-0000-0000-0000-000000000001"
    ).status_code == 401
    assert client.post(
        "/api/assistant/ask",
        json={"message": "Show account details"},
    ).status_code == 401
    assert client.get(
        "/api/auth/me", headers=auth_headers("not-a-valid-token")
    ).status_code == 401
    incorrectly_signed = jwt.encode(
        {"sub": "00000000-0000-0000-0000-000000000001"},
        "different-test-secret-that-must-not-be-accepted",
        algorithm="HS256",
    )
    assert client.get(
        "/api/auth/me", headers=auth_headers(incorrectly_signed)
    ).status_code == 401


def test_expired_jwt_is_rejected(client: TestClient):
    registration = register(client, "expired@example.com")
    expired_token = jwt.encode(
        {
            "sub": registration["user"]["id"],
            "iat": datetime.now(timezone.utc) - timedelta(minutes=10),
            "exp": datetime.now(timezone.utc) - timedelta(minutes=5),
        },
        settings.jwt_secret_key,
        algorithm="HS256",
    )
    response = client.get(
        "/api/auth/me", headers=auth_headers(expired_token)
    )
    assert response.status_code == 401


def test_next_month_forecast_uses_only_authenticated_users_transactions(
    client: TestClient,
):
    first = register(client, "forecast-first@example.com")
    second = register(client, "forecast-second@example.com")
    today = date.today()

    for headers, income, expenses in (
        (auth_headers(first["access_token"]), "1000.00", "600.00"),
        (auth_headers(second["access_token"]), "10000.00", "100.00"),
    ):
        for months_ago in (3, 2, 1):
            month_index = today.year * 12 + today.month - 1 - months_ago
            transaction_date = date(
                month_index // 12,
                month_index % 12 + 1,
                15,
            ).isoformat()
            for transaction_type, amount, category in (
                ("income", income, "Salary"),
                ("expense", expenses, "Food"),
            ):
                created = client.post(
                    "/api/transactions",
                    headers=headers,
                    json={
                        "date": transaction_date,
                        "description": f"{category} forecast history",
                        "amount": amount,
                        "type": transaction_type,
                        "category": category,
                    },
                )
                assert created.status_code == 201

    first_forecast = client.post(
        "/api/assistant/ask",
        headers=auth_headers(first["access_token"]),
        json={"message": "Predict my next month's savings."},
    ).json()["savings"]["next_month_forecast"]
    second_forecast = client.post(
        "/api/assistant/ask",
        headers=auth_headers(second["access_token"]),
        json={"message": "Predict my next month's savings."},
    ).json()["savings"]["next_month_forecast"]

    assert first_forecast["estimated_next_month_income"] == 1000.0
    assert first_forecast["estimated_next_month_expenses"] == 600.0
    assert first_forecast["estimated_next_month_savings"] == 400.0
    assert second_forecast["estimated_next_month_income"] == 10000.0
    assert second_forecast["estimated_next_month_expenses"] == 100.0
    assert second_forecast["estimated_next_month_savings"] == 9900.0


def test_registration_validates_email_and_password_length(client: TestClient):
    invalid_email = client.post(
        "/api/auth/register",
        json={"name": "User", "email": "not-an-email", "password": "12345678"},
    )
    short_password = client.post(
        "/api/auth/register",
        json={"name": "User", "email": "valid@example.com", "password": "short"},
    )
    assert invalid_email.status_code == 422
    assert short_password.status_code == 422


def test_malformed_stored_password_hash_fails_closed():
    assert verify_password("any-password", "not-a-password-hash") is False
