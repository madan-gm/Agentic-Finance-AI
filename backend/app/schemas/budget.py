from decimal import Decimal
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator


class BudgetCreate(BaseModel):
    year: int = Field(ge=1900, le=9999)
    month: int = Field(ge=1, le=12)
    category: str = Field(min_length=1, max_length=100)
    amount: Decimal = Field(gt=0, max_digits=12, decimal_places=2)

    @field_validator("category")
    @classmethod
    def normalize_category(cls, value: str) -> str:
        normalized = " ".join(value.split())
        if not normalized:
            raise ValueError("Category must not be blank.")
        return normalized


class BudgetUpdate(BaseModel):
    amount: Decimal = Field(gt=0, max_digits=12, decimal_places=2)
    confirm_change: bool


class BudgetRecordResponse(BaseModel):
    id: UUID
    year: int
    month: int
    category: str
    amount: Decimal
    is_approved: bool
    is_suggestion: Literal[False] = False

    model_config = ConfigDict(from_attributes=True)


class BudgetCategoryTracking(BaseModel):
    category: str
    budget_id: UUID | None = None
    budget_amount: Decimal | None
    actual_spending: Decimal
    remaining: Decimal | None
    utilization_percent: Decimal | None
    status: Literal[
        "under_limit",
        "approaching",
        "at_limit",
        "exceeded",
        "unbudgeted",
    ]
    is_approved: bool
    is_suggestion: Literal[False] = False


class BudgetWarning(BaseModel):
    category: str
    status: Literal["approaching", "at_limit", "exceeded"]
    message: str
    budget_amount: Decimal
    actual_spending: Decimal
    utilization_percent: Decimal


class BudgetOverviewResponse(BaseModel):
    year: int
    month: int
    budgets: list[BudgetCategoryTracking]
    warnings: list[BudgetWarning]
    is_suggestion: Literal[False] = False


class BudgetRecommendationRequest(BaseModel):
    year: int = Field(ge=1900, le=9999)
    month: int = Field(ge=1, le=12)
    monthly_savings_goal: Decimal | None = Field(
        default=None,
        ge=0,
        max_digits=12,
        decimal_places=2,
    )


class BudgetRecommendation(BaseModel):
    category: str
    suggested_monthly_limit: Decimal = Field(ge=0)
    average_monthly_spending: Decimal = Field(ge=0)
    rationale: str


class BudgetRecommendationsResponse(BaseModel):
    year: int
    month: int
    history_months: int
    average_monthly_income: Decimal
    monthly_savings_goal: Decimal | None
    recommendations: list[BudgetRecommendation]
    is_suggestion: Literal[True] = True
    is_approved: Literal[False] = False
