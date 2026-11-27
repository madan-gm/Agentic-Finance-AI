from decimal import Decimal
from datetime import date
from uuid import UUID

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from pydantic import ValidationError
from sqlalchemy import delete, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.agents.categorization_agent import CategorizationAgent
from app.database import get_db
from app.models import Transaction, User
from app.schemas import (
    CsvImportRequest,
    CsvImportResponse,
    CsvPreviewResponse,
    DeleteTransactionsByMonthResponse,
    TransactionCreate,
    TransactionResponse,
)
from app.security import get_current_user
from app.services.csv_processor import (
    MAX_CSV_BYTES,
    preview_transactions_csv,
)

router = APIRouter(prefix="/transactions", tags=["Transactions"])
categorization_agent = CategorizationAgent()


@router.post("/import/preview", response_model=CsvPreviewResponse)
async def preview_csv_import(
    file: UploadFile = File(...),
    _user: User = Depends(get_current_user),
) -> dict:
    filename = (file.filename or "").strip()
    if not filename.casefold().endswith(".csv"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Upload a .csv file.",
        )

    content = await file.read(MAX_CSV_BYTES + 1)
    try:
        return preview_transactions_csv(content)
    except ValueError as error:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(error),
        ) from None


@router.post("/import", response_model=CsvImportResponse)
def import_csv_transactions(
    payload: CsvImportRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    errors = []
    candidates: list[TransactionCreate] = []
    for index, record in enumerate(payload.records, start=1):
        row_number = _row_number(record.get("row_number"), index)
        transaction_record = {
            key: value
            for key, value in record.items()
            if key not in {"row_number", "user_id"}
        }
        try:
            data = TransactionCreate.model_validate(transaction_record)
        except ValidationError as error:
            errors.append(
                {
                    "row_number": row_number,
                    "errors": [
                        _safe_validation_message(item)
                        for item in error.errors()
                    ],
                }
            )
            continue

        description = data.description.strip()
        if not description:
            errors.append(
                {
                    "row_number": row_number,
                    "errors": ["Description is required."],
                }
            )
            continue
        candidates.append(data.model_copy(update={"description": description}))

    try:
        db.execute(
            select(User.id).where(User.id == user.id).with_for_update()
        ).first()
        existing_rows = db.execute(
            select(
                Transaction.date,
                Transaction.description,
                Transaction.amount,
                Transaction.type,
            ).where(Transaction.user_id == user.id)
        ).all()
    except SQLAlchemyError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not import transactions. No records were saved.",
        ) from None
    known_keys = {
        _duplicate_key(row.date, row.description, row.amount, row.type)
        for row in existing_rows
    }

    transactions_to_add = []
    skipped_duplicates = 0
    for data in candidates:
        key = _duplicate_key(data.date, data.description, data.amount, data.type)
        if key in known_keys:
            skipped_duplicates += 1
            continue
        known_keys.add(key)

        category = data.category.strip()
        if not category or category.casefold() == "uncategorized":
            result = categorization_agent.run(
                {
                    "description": data.description,
                    "type": data.type,
                    "amount": data.amount,
                    "date": data.date,
                }
            )
            category = result["category"]
        transactions_to_add.append(
            Transaction(
                date=data.date,
                description=data.description,
                amount=data.amount,
                type=data.type,
                category=category,
                user_id=user.id,
            )
        )

    try:
        db.add_all(transactions_to_add)
        db.commit()
    except SQLAlchemyError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not import transactions. No records were saved.",
        ) from None

    return {
        "imported_records": len(transactions_to_add),
        "skipped_duplicates": skipped_duplicates,
        "invalid_records": len(errors),
        "errors": errors,
    }


@router.get("", response_model=list[TransactionResponse])
def list_transactions(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[Transaction]:
    statement = select(Transaction).order_by(
        Transaction.created_at.desc().nullslast(),
        Transaction.date.desc(),
    ).where(Transaction.user_id == user.id)
    return list(db.scalars(statement).all())


@router.post(
    "",
    response_model=TransactionResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_transaction(
    payload: TransactionCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> Transaction:
    transaction_data = payload.model_dump()
    category = payload.category
    if (
        "category" not in payload.model_fields_set
        or not category.strip()
        or category.strip().casefold() == "uncategorized"
    ):
        result = categorization_agent.run(
            {
                "description": payload.description,
                "type": payload.type,
                "amount": payload.amount,
                "date": payload.date,
            }
        )
        category = result["category"]

    transaction_data["category"] = category
    transaction = Transaction(**transaction_data, user_id=user.id)
    db.add(transaction)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Transaction violates database constraints.",
        ) from None
    db.refresh(transaction)
    return transaction


def _row_number(value: object, fallback: int) -> int:
    if isinstance(value, int) and not isinstance(value, bool) and value >= 1:
        return value
    return fallback


def _safe_validation_message(error: dict) -> str:
    location = error.get("loc", ())
    field = str(location[-1]) if location else "record"
    message = str(error.get("msg", "Invalid value."))
    return f"{field}: {message}"


def _duplicate_key(
    transaction_date: object,
    description: str,
    amount: Decimal,
    transaction_type: str,
) -> tuple[object, str, Decimal, str]:
    normalized_description = " ".join(description.split()).casefold()
    return (
        transaction_date,
        normalized_description,
        Decimal(amount).quantize(Decimal("0.01")),
        transaction_type.casefold(),
    )


@router.delete(
    "/by-month",
    response_model=DeleteTransactionsByMonthResponse,
)
def delete_transactions_by_month(
    month: int = Query(ge=1, le=12),
    year: int = Query(ge=1900, le=9999),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    start = date(year, month, 1)
    if month == 12 and year == 9999:
        date_filter = Transaction.date <= date.max
    elif month == 12:
        date_filter = Transaction.date < date(year + 1, 1, 1)
    else:
        date_filter = Transaction.date < date(year, month + 1, 1)

    statement = delete(Transaction).where(
        Transaction.user_id == user.id,
        Transaction.date >= start,
        date_filter,
    )
    try:
        result = db.execute(statement)
        deleted_count = max(result.rowcount or 0, 0)
        db.commit()
    except SQLAlchemyError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not delete transactions for this month.",
        ) from None

    return {
        "month": month,
        "year": year,
        "deleted_count": deleted_count,
    }


@router.delete(
    "/{transaction_id}",
    response_model=TransactionResponse,
)
def delete_transaction(
    transaction_id: UUID,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> Transaction:
    transaction = db.scalar(
        select(Transaction).where(
            Transaction.id == transaction_id,
            Transaction.user_id == user.id,
        )
    )
    if transaction is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Transaction not found",
        )

    db.delete(transaction)
    db.commit()
    return transaction
