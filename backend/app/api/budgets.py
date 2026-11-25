from calendar import monthrange
from datetime import date
from decimal import Decimal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.agents.analysis_agent import AnalysisAgent
from app.agents.budget_agent import BudgetAgent
from app.database import get_db
from app.models import Budget, Transaction, User
from app.schemas.budget import (
    BudgetCreate,
    BudgetOverviewResponse,
    BudgetRecordResponse,
    BudgetRecommendationRequest,
    BudgetRecommendationsResponse,
    BudgetUpdate,
)
from app.security import get_current_user

router = APIRouter(prefix="/budgets", tags=["Budgets"])
budget_agent = BudgetAgent()
analysis_agent = AnalysisAgent()


@router.get("", response_model=BudgetOverviewResponse)
def list_budgets(
    year: int | None = Query(default=None, ge=1900, le=9999),
    month: int | None = Query(default=None, ge=1, le=12),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    target_year, target_month = _resolve_period(year, month)
    budget_rows = db.scalars(
        select(Budget).where(
            Budget.user_id == user.id,
            Budget.year == target_year,
            Budget.month == target_month,
            Budget.is_approved.is_(True),
        )
    ).all()
    start = date(target_year, target_month, 1)
    end = date(target_year, target_month, monthrange(target_year, target_month)[1])
    transactions = db.scalars(
        select(Transaction).where(
            Transaction.user_id == user.id,
            Transaction.type == "expense",
            Transaction.date >= start,
            Transaction.date <= end,
        )
    ).all()
    result = budget_agent.run(
        {
            "year": target_year,
            "month": target_month,
            "transactions": [_transaction_context(item) for item in transactions],
            "budgets": [_budget_context(item) for item in budget_rows],
        }
    )
    return {
        "year": target_year,
        "month": target_month,
        "budgets": result["budgets"],
        "warnings": result["warnings"],
        "is_suggestion": False,
    }


@router.post(
    "",
    response_model=BudgetRecordResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_budget(
    payload: BudgetCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    existing = db.scalar(
        select(Budget.id).where(
            Budget.user_id == user.id,
            Budget.year == payload.year,
            Budget.month == payload.month,
            func.lower(Budget.category) == payload.category.casefold(),
        )
    )
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A budget already exists for this category and month.",
        )

    budget = Budget(
        user_id=user.id,
        year=payload.year,
        month=payload.month,
        category=payload.category,
        amount=payload.amount,
        is_approved=True,
    )
    db.add(budget)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A budget already exists for this category and month.",
        ) from None
    db.refresh(budget)
    return _budget_record(budget)


@router.put("/{budget_id}", response_model=BudgetRecordResponse)
def update_budget(
    budget_id: UUID,
    payload: BudgetUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    if not payload.confirm_change:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Confirm the change before updating an approved budget.",
        )

    budget = db.scalar(
        select(Budget).where(
            Budget.id == budget_id,
            Budget.user_id == user.id,
        )
    )
    if budget is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Budget not found.",
        )

    budget.amount = payload.amount
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Budget violates database constraints.",
        ) from None
    db.refresh(budget)
    return _budget_record(budget)


@router.post(
    "/recommendations",
    response_model=BudgetRecommendationsResponse,
)
def recommend_budgets(
    payload: BudgetRecommendationRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    history_start = _history_start(payload.year, payload.month)
    target_start = date(payload.year, payload.month, 1)
    transactions = db.scalars(
        select(Transaction).where(
            Transaction.user_id == user.id,
            Transaction.date >= history_start,
            Transaction.date < target_start,
        )
    ).all()
    transaction_data = [_transaction_context(item) for item in transactions]
    analysis = analysis_agent.run({"transactions": transaction_data})
    result = budget_agent.run(
        {
            "year": payload.year,
            "month": payload.month,
            "transactions": transaction_data,
            "monthly_savings_goal": payload.monthly_savings_goal,
            "analysis": analysis,
            "recommend": True,
        }
    )
    return {
        key: result[key]
        for key in (
            "year",
            "month",
            "history_months",
            "average_monthly_income",
            "monthly_savings_goal",
            "recommendations",
            "is_suggestion",
            "is_approved",
        )
    }


def _resolve_period(year: int | None, month: int | None) -> tuple[int, int]:
    if year is None and month is None:
        today = date.today()
        return today.year, today.month
    if year is None or month is None:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Provide both year and month, or neither.",
        )
    return year, month


def _history_start(year: int, month: int) -> date:
    target_index = year * 12 + month - 1
    first_history_index = target_index - 3
    return date(first_history_index // 12, first_history_index % 12 + 1, 1)


def _transaction_context(transaction: Transaction) -> dict:
    return {
        "date": transaction.date,
        "type": transaction.type,
        "amount": transaction.amount,
        "category": transaction.category,
    }


def _budget_context(budget: Budget) -> dict:
    return {
        "id": budget.id,
        "category": budget.category,
        "amount": budget.amount,
        "is_approved": budget.is_approved,
    }


def _budget_record(budget: Budget) -> dict:
    return {
        "id": budget.id,
        "year": budget.year,
        "month": budget.month,
        "category": budget.category,
        "amount": Decimal(budget.amount),
        "is_approved": budget.is_approved,
        "is_suggestion": False,
    }
