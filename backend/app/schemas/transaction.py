from datetime import date
from decimal import Decimal
from typing import Any, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class TransactionCreate(BaseModel):
    date: date
    description: str = Field(min_length=1, max_length=200)
    amount: Decimal = Field(gt=0, max_digits=12, decimal_places=2)
    type: Literal["income", "expense"]
    category: str = Field(default="Uncategorized", max_length=100)


class TransactionResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    date: date
    description: str
    amount: float
    type: str
    category: str


class CsvInvalidRow(BaseModel):
    row_number: int
    errors: list[str]


class CsvPreviewSummary(BaseModel):
    total_rows: int
    valid_rows: int
    invalid_rows: int


class CsvPreviewResponse(BaseModel):
    valid_rows: list[dict[str, Any]]
    invalid_rows: list[CsvInvalidRow]
    summary: CsvPreviewSummary


class CsvImportRequest(BaseModel):
    records: list[dict[str, Any]] = Field(max_length=10_000)


class CsvImportResponse(BaseModel):
    imported_records: int
    skipped_duplicates: int
    invalid_records: int
    errors: list[CsvInvalidRow]


class DeleteTransactionsByMonthResponse(BaseModel):
    month: int
    year: int
    deleted_count: int
