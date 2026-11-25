from datetime import date

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.agents.orchestrator import AgentOrchestrator
from app.database import get_db
from app.models import Budget, Transaction, User
from app.schemas import TransactionResponse
from app.security import get_current_user

router = APIRouter(prefix="/assistant", tags=["AI Assistant"])
orchestrator = AgentOrchestrator()

class AssistantRequest(BaseModel):
    message: str = Field(min_length=1, max_length=1000)

@router.post("/ask")
def ask_assistant(
    payload: AssistantRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    transactions = db.scalars(
        select(Transaction).where(Transaction.user_id == user.id)
    ).all()
    today = date.today()
    budgets = db.scalars(
        select(Budget).where(
            Budget.user_id == user.id,
            Budget.year == today.year,
            Budget.month == today.month,
            Budget.is_approved.is_(True),
        )
    ).all()
    transaction_data = [
        TransactionResponse.model_validate(transaction).model_dump(mode="json")
        for transaction in transactions
    ]
    budget_data = [
        {
            "category": budget.category,
            "amount": budget.amount,
            "is_approved": budget.is_approved,
        }
        for budget in budgets
    ]
    return orchestrator.handle_request(
        payload.message,
        transaction_data,
        budgets=budget_data,
    )
