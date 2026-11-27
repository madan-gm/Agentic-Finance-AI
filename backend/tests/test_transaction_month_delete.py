from uuid import UUID

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app.main import app
from app.models import Transaction


@pytest.fixture
def month_delete_client():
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
    original_overrides = app.dependency_overrides.copy()

    def override_get_db():
        session = test_session()
        try:
            yield session
        finally:
            session.close()

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as client:
            yield client, test_session
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(original_overrides)
        Base.metadata.drop_all(engine)
        engine.dispose()


def _register(client: TestClient, email: str) -> dict:
    response = client.post(
        "/api/auth/register",
        json={
            "name": "Month Delete User",
            "email": email,
            "password": "valid-pass-123",
        },
    )
    assert response.status_code == 201
    return response.json()


def _headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _create_transaction(client: TestClient, token: str, date: str) -> dict:
    response = client.post(
        "/api/transactions",
        headers=_headers(token),
        json={
            "date": date,
            "description": f"Transaction {date}",
            "amount": "10.00",
            "type": "expense",
            "category": "Food",
        },
    )
    assert response.status_code == 201
    return response.json()


def test_delete_month_is_scoped_to_user_and_selected_period(month_delete_client):
    client, test_session = month_delete_client
    owner = _register(client, "month-delete-owner@example.com")
    other_user = _register(client, "month-delete-other@example.com")
    _create_transaction(client, owner["access_token"], "2026-03-01")
    _create_transaction(client, owner["access_token"], "2026-03-31")
    _create_transaction(client, owner["access_token"], "2026-04-01")
    _create_transaction(client, other_user["access_token"], "2026-03-15")

    response = client.delete(
        "/api/transactions/by-month",
        headers=_headers(owner["access_token"]),
        params={"month": 3, "year": 2026},
    )

    assert response.status_code == 200
    assert response.json() == {"month": 3, "year": 2026, "deleted_count": 2}
    with test_session() as session:
        remaining = session.scalars(select(Transaction)).all()
    assert len(remaining) == 2
    assert {
        (str(item.user_id), item.date.isoformat()) for item in remaining
    } == {
        (owner["user"]["id"], "2026-04-01"),
        (other_user["user"]["id"], "2026-03-15"),
    }


def test_delete_month_with_no_transactions_returns_zero(month_delete_client):
    client, _ = month_delete_client
    user = _register(client, "month-delete-empty@example.com")

    response = client.delete(
        "/api/transactions/by-month",
        headers=_headers(user["access_token"]),
        params={"month": 1, "year": 2026},
    )

    assert response.status_code == 200
    assert response.json()["deleted_count"] == 0


@pytest.mark.parametrize(
    "params",
    [{"month": 0, "year": 2026}, {"month": 13, "year": 2026}, {"month": 1, "year": 1899}],
)
def test_delete_month_validates_period(month_delete_client, params):
    client, _ = month_delete_client
    user = _register(client, "month-delete-invalid@example.com")

    response = client.delete(
        "/api/transactions/by-month",
        headers=_headers(user["access_token"]),
        params=params,
    )

    assert response.status_code == 422


def test_delete_month_requires_authentication(month_delete_client):
    client, _ = month_delete_client
    response = client.delete(
        "/api/transactions/by-month",
        params={"month": 3, "year": 2026},
    )
    assert response.status_code == 401


def test_delete_month_rolls_back_after_database_failure(
    month_delete_client,
    monkeypatch,
):
    client, test_session = month_delete_client
    user = _register(client, "month-delete-rollback@example.com")
    transaction = _create_transaction(client, user["access_token"], "2026-03-15")

    def fail_commit(_session):
        raise SQLAlchemyError("database failure")

    monkeypatch.setattr(Session, "commit", fail_commit)
    response = client.delete(
        "/api/transactions/by-month",
        headers=_headers(user["access_token"]),
        params={"month": 3, "year": 2026},
    )

    assert response.status_code == 500
    with test_session() as session:
        remaining = session.scalars(
            select(Transaction).where(
                Transaction.id == UUID(transaction["id"]),
                Transaction.user_id == UUID(user["user"]["id"]),
            )
        ).all()
    assert len(remaining) == 1
