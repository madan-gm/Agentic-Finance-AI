from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.agents.categorization_agent import CategorizationAgent
from app.database import get_db
from app.models import Transaction, User
from app.schemas import TransactionCreate, TransactionResponse
from app.security import get_current_user

router = APIRouter(prefix="/transactions", tags=["Transactions"])
categorization_agent = CategorizationAgent()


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
