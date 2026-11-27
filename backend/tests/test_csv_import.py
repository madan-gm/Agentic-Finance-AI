from datetime import date
from decimal import Decimal
from uuid import UUID

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.agents import categorization_agent as categorization_agent_module
from app.database import Base, get_db
from app.main import app
from app.models import Transaction


@pytest.fixture
def csv_client(monkeypatch):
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
    monkeypatch.setattr(
        categorization_agent_module,
        "generate_categorization_response",
        lambda *_args, **_kwargs: None,
    )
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
            "name": "CSV Test User",
            "email": email,
            "password": "valid-pass-123",
        },
    )
    assert response.status_code == 201
    return response.json()


def _auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _upload(client: TestClient, token: str, content: bytes):
    return client.post(
        "/api/transactions/import/preview",
        headers=_auth(token),
        files={"file": ("transactions.csv", content, "text/csv")},
    )


def test_preview_valid_csv_is_normalized_and_does_not_save(csv_client):
    client, test_session = csv_client
    user = _register(client, "csv-preview@example.com")

    response = _upload(
        client,
        user["access_token"],
        b" DATE , Description ,AMOUNT,Type,CATEGORY,user_id\r\n"
        b"2026-03-01,Salary,2500.00,INCOME,Salary,another-user\r\n",
    )

    assert response.status_code == 200
    result = response.json()
    assert result["summary"] == {
        "total_rows": 1,
        "valid_rows": 1,
        "invalid_rows": 0,
    }
    assert result["valid_rows"] == [
        {
            "row_number": 2,
            "date": "2026-03-01",
            "description": "Salary",
            "amount": "2500.00",
            "type": "income",
            "category": "Salary",
        }
    ]
    with test_session() as session:
        assert session.scalars(select(Transaction)).all() == []


def test_preview_reports_invalid_values_with_source_row_numbers(csv_client):
    client, _ = csv_client
    user = _register(client, "csv-invalid@example.com")
    response = _upload(
        client,
        user["access_token"],
        b"date,description,amount,type\r\n"
        b"not-a-date,,0,transfer\r\n"
        b"2026-02-01,Too precise,1.234,expense\r\n",
    )

    assert response.status_code == 200
    result = response.json()
    assert result["summary"] == {
        "total_rows": 2,
        "valid_rows": 0,
        "invalid_rows": 2,
    }
    assert result["invalid_rows"][0]["row_number"] == 2
    assert "Date must be a valid date" in result["invalid_rows"][0]["errors"][0]
    assert "Description is required." in result["invalid_rows"][0]["errors"]
    assert "Amount must be greater than zero." in result["invalid_rows"][0]["errors"]
    assert "Type must be income or expense." in result["invalid_rows"][0]["errors"]
    assert result["invalid_rows"][1]["row_number"] == 3
    assert "two decimal places" in result["invalid_rows"][1]["errors"][0]


def test_preview_converts_bank_statement_debits_and_credits(csv_client):
    client, _ = csv_client
    user = _register(client, "csv-bank-valid@example.com")
    response = _upload(
        client,
        user["access_token"],
        b" TRANSACTION_DATE ,VALUE_DATE, Description ,Reference_ID,DEBIT,CREDIT,BALANCE\r\n"
        b"2026-03-01,2026-03-02,Groceries,ref-1,45.20,,1000.00\r\n"
        b"2026-03-03,2026-03-03,Salary,ref-2,,2500.00,3500.00\r\n"
        b"2026-03-05,2026-03-06,Transport,ref-3,12.00,,3488.00\r\n",
    )

    assert response.status_code == 200
    rows = response.json()["valid_rows"]
    assert [(row["amount"], row["type"]) for row in rows] == [
        ("45.20", "expense"),
        ("2500.00", "income"),
        ("12.00", "expense"),
    ]
    assert [row["date"] for row in rows] == [
        "2026-03-01",
        "2026-03-03",
        "2026-03-05",
    ]
    assert all(row["category"] == "Uncategorized" for row in rows)


@pytest.mark.parametrize(
    ("debit", "credit", "transaction_date", "expected_error"),
    [
        ("10", "20", "2026-03-01", "Exactly one"),
        ("", "", "2026-03-01", "Either debit or credit"),
        ("-1", "", "2026-03-01", "cannot be negative"),
        ("abc", "", "2026-03-01", "valid number"),
        ("1.234", "", "2026-03-01", "two decimal places"),
        ("", "2", "invalid-date", "Transaction date must be a valid date"),
    ],
)
def test_bank_preview_rejects_invalid_rows(
    csv_client,
    debit: str,
    credit: str,
    transaction_date: str,
    expected_error: str,
):
    client, _ = csv_client
    user = _register(
        client,
        f"csv-bank-invalid-{debit}-{credit}-{transaction_date}@example.com",
    )
    content = (
        "transaction_date,description,debit,credit\n"
        f"{transaction_date},Purchase,{debit},{credit}\n"
    ).encode()
    response = _upload(client, user["access_token"], content)

    assert response.status_code == 200
    invalid_rows = response.json()["invalid_rows"]
    assert len(invalid_rows) == 1
    assert any(expected_error in error for error in invalid_rows[0]["errors"])


def test_bank_preview_reports_missing_columns(csv_client):
    client, _ = csv_client
    user = _register(client, "csv-bank-missing@example.com")
    response = _upload(
        client,
        user["access_token"],
        b"transaction_date,description,debit\n2026-03-01,Purchase,10\n",
    )

    assert response.status_code == 400
    assert "credit" in response.json()["detail"]


@pytest.mark.parametrize(
    ("content", "message"),
    [
        (b"", "CSV file is empty."),
        (b"date,description,amount\n2026-01-01,a,1\n", "missing required columns"),
    ],
)
def test_preview_rejects_empty_or_missing_required_columns(
    csv_client,
    content: bytes,
    message: str,
):
    client, _ = csv_client
    user = _register(client, "csv-missing@example.com")
    response = _upload(client, user["access_token"], content)

    assert response.status_code == 400
    assert message in response.json()["detail"]


def test_preview_rejects_unsupported_and_oversized_files(csv_client):
    client, _ = csv_client
    user = _register(client, "csv-size@example.com")
    unsupported = client.post(
        "/api/transactions/import/preview",
        headers=_auth(user["access_token"]),
        files={"file": ("transactions.txt", b"date", "text/plain")},
    )
    oversized = client.post(
        "/api/transactions/import/preview",
        headers=_auth(user["access_token"]),
        files={
            "file": (
                "transactions.csv",
                b"x" * (5 * 1024 * 1024 + 1),
                "text/csv",
            )
        },
    )

    assert unsupported.status_code == 400
    assert "Upload a .csv file." == unsupported.json()["detail"]
    assert oversized.status_code == 400
    assert "5 MB" in oversized.json()["detail"]


def test_import_revalidates_deduplicates_and_isolates_users(
    csv_client,
    monkeypatch,
):
    client, test_session = csv_client
    first_user = _register(client, "csv-owner@example.com")
    second_user = _register(client, "csv-other@example.com")
    categorized = []

    def categorize(context):
        categorized.append(context)
        return {"category": "Food"}

    monkeypatch.setattr(
        "app.api.transactions.categorization_agent.run",
        categorize,
    )
    preview = _upload(
        client,
        first_user["access_token"],
        b"date,description,amount,type,category\r\n"
        b"2026-04-02,  Cafe purchase  ,12.50,expense,\r\n"
        b"2026-04-02,Cafe purchase,12.50,expense,Uncategorized\r\n"
        b"bad-date,Invalid row,5,expense,\r\n",
    )
    assert preview.status_code == 200
    records = preview.json()["valid_rows"]
    records[0]["user_id"] = second_user["user"]["id"]
    records[0]["amount"] = "0"
    records.append(
        {
            "row_number": 99,
            "date": "2026-04-02",
            "description": "  Cafe purchase  ",
            "amount": "12.50",
            "type": "expense",
            "category": "Uncategorized",
            "user_id": second_user["user"]["id"],
        }
    )

    imported = client.post(
        "/api/transactions/import",
        headers=_auth(first_user["access_token"]),
        json={"records": records},
    )
    assert imported.status_code == 200
    result = imported.json()
    assert result["imported_records"] == 1
    assert result["skipped_duplicates"] == 1
    assert result["invalid_records"] == 1
    assert result["errors"][0]["row_number"] == records[0]["row_number"]

    with test_session() as session:
        owner_records = session.scalars(
            select(Transaction).where(
                Transaction.user_id == UUID(first_user["user"]["id"])
            )
        ).all()
        other_records = session.scalars(
            select(Transaction).where(
                Transaction.user_id == UUID(second_user["user"]["id"])
            )
        ).all()
        assert len(owner_records) == 1
        assert owner_records[0].category == "Food"
        assert owner_records[0].amount == Decimal("12.50")
        assert other_records == []
    assert categorized


def test_existing_owner_transaction_is_skipped_as_duplicate(csv_client):
    client, _ = csv_client
    user = _register(client, "csv-duplicate@example.com")
    original = client.post(
        "/api/transactions",
        headers=_auth(user["access_token"]),
        json={
            "date": "2026-05-01",
            "description": "Cafe Purchase",
            "amount": "10.00",
            "type": "expense",
            "category": "Food",
        },
    )
    assert original.status_code == 201

    imported = client.post(
        "/api/transactions/import",
        headers=_auth(user["access_token"]),
        json={
            "records": [
                {
                    "row_number": 2,
                    "date": "2026-05-01",
                    "description": " cafe   purchase ",
                    "amount": "10.00",
                    "type": "expense",
                    "category": "Food",
                }
            ]
        },
    )

    assert imported.status_code == 200
    assert imported.json()["imported_records"] == 0
    assert imported.json()["skipped_duplicates"] == 1


def test_reimporting_bank_statement_rows_skips_existing_transactions(
    csv_client,
    monkeypatch,
):
    client, _ = csv_client
    user = _register(client, "csv-bank-duplicate@example.com")
    monkeypatch.setattr(
        "app.api.transactions.categorization_agent.run",
        lambda _context: {"category": "Food"},
    )
    preview = _upload(
        client,
        user["access_token"],
        b"transaction_date,description,reference_id,debit,credit\n"
        b"2026-03-01,Groceries,bank-ref-17,45.20,\n",
    )
    records = preview.json()["valid_rows"]
    for _ in range(2):
        response = client.post(
            "/api/transactions/import",
            headers=_auth(user["access_token"]),
            json={"records": records},
        )
        assert response.status_code == 200
    assert response.json()["imported_records"] == 0
    assert response.json()["skipped_duplicates"] == 1


def test_import_endpoints_require_authentication(csv_client):
    client, _ = csv_client

    preview = client.post(
        "/api/transactions/import/preview",
        files={"file": ("transactions.csv", b"date,description,amount,type")},
    )
    imported = client.post(
        "/api/transactions/import",
        json={"records": []},
    )

    assert preview.status_code == 401
    assert imported.status_code == 401


def test_import_rolls_back_all_rows_on_database_failure(
    csv_client,
    monkeypatch,
):
    client, test_session = csv_client
    user = _register(client, "csv-rollback@example.com")

    def fail_commit(_session):
        raise SQLAlchemyError("database failure")

    monkeypatch.setattr(Session, "commit", fail_commit)
    response = client.post(
        "/api/transactions/import",
        headers=_auth(user["access_token"]),
        json={
            "records": [
                {
                    "row_number": 2,
                    "date": date.today().isoformat(),
                    "description": "Grocery purchase",
                    "amount": "18.25",
                    "type": "expense",
                    "category": "Food",
                },
                {
                    "row_number": 3,
                    "date": date.today().isoformat(),
                    "description": "Salary",
                    "amount": "500.00",
                    "type": "income",
                    "category": "Salary",
                },
            ]
        },
    )

    assert response.status_code == 500
    assert "No records were saved." in response.json()["detail"]
    with test_session() as session:
        assert session.scalars(
            select(Transaction).where(
                Transaction.user_id == UUID(user["user"]["id"])
            )
        ).all() == []
