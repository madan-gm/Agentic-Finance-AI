import csv
import io
import re
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any

MAX_CSV_BYTES = 5 * 1024 * 1024
MAX_CSV_ROWS = 10_000
REQUIRED_COLUMNS = {"date", "description", "amount", "type"}
BANK_REQUIRED_COLUMNS = {"transaction_date", "description", "debit", "credit"}
_BANK_HEADERS = {"transaction_date", "debit", "credit"}


def preview_transactions_csv(content: bytes) -> dict[str, Any]:
    if not content:
        raise ValueError("CSV file is empty.")
    if len(content) > MAX_CSV_BYTES:
        raise ValueError("CSV file exceeds the 5 MB size limit.")

    try:
        text = content.decode("utf-8-sig")
    except UnicodeDecodeError:
        raise ValueError("CSV file must use UTF-8 encoding.") from None

    stream = io.StringIO(text, newline="")
    try:
        reader = csv.reader(stream)
        try:
            raw_headers = next(reader)
        except StopIteration:
            raise ValueError("CSV file is empty.") from None

        headers = [header.strip().casefold() for header in raw_headers]
        if not any(headers):
            raise ValueError("CSV file must contain a header row.")
        if len(set(headers)) != len(headers):
            raise ValueError("CSV contains duplicate column names.")

        bank_format = bool(_BANK_HEADERS.intersection(headers))
        required_columns = BANK_REQUIRED_COLUMNS if bank_format else REQUIRED_COLUMNS
        missing = required_columns - set(headers)
        if missing:
            names = ", ".join(sorted(missing))
            raise ValueError(f"CSV is missing required columns: {names}.")

        valid_rows = []
        invalid_rows = []
        total_rows = 0
        for row_number, values in enumerate(reader, start=2):
            if not values or all(not value.strip() for value in values):
                continue
            total_rows += 1
            if total_rows > MAX_CSV_ROWS:
                raise ValueError(
                    f"CSV exceeds the {MAX_CSV_ROWS:,} row limit."
                )

            if len(values) > len(headers):
                invalid_rows.append(
                    {
                        "row_number": row_number,
                        "errors": ["Row contains more values than the header."],
                    }
                )
                continue
            values += [""] * (len(headers) - len(values))
            raw_record = dict(zip(headers, values, strict=True))
            if bank_format:
                record, errors = _validate_bank_record(raw_record)
            else:
                record, errors = _validate_record(raw_record)
            if errors:
                invalid_rows.append(
                    {"row_number": row_number, "errors": errors}
                )
            else:
                valid_rows.append({"row_number": row_number, **record})
    except csv.Error:
        raise ValueError("CSV contains malformed rows.") from None

    return {
        "valid_rows": valid_rows,
        "invalid_rows": invalid_rows,
        "summary": {
            "total_rows": total_rows,
            "valid_rows": len(valid_rows),
            "invalid_rows": len(invalid_rows),
        },
    }


def _validate_bank_record(
    raw: dict[str, str],
) -> tuple[dict[str, Any], list[str]]:
    errors = []
    parsed_date = _parse_date(raw.get("transaction_date", "").strip())
    if parsed_date is None:
        errors.append(
            "Transaction date must be a valid date "
            "(YYYY-MM-DD, DD/MM/YYYY, or MM/DD/YYYY)."
        )

    description = raw.get("description", "").strip()
    if not description:
        errors.append("Description is required.")
    elif len(description) > 200:
        errors.append("Description must be 200 characters or fewer.")

    debit, debit_errors = _parse_bank_amount(raw.get("debit", ""), "Debit")
    credit, credit_errors = _parse_bank_amount(raw.get("credit", ""), "Credit")
    errors.extend(debit_errors)
    errors.extend(credit_errors)

    if debit is not None and credit is not None:
        if debit > 0 and credit > 0:
            errors.append("Exactly one of debit or credit must be greater than zero.")
        elif debit == 0 and credit == 0:
            errors.append("Either debit or credit must be greater than zero.")

    if errors:
        return {}, errors
    assert parsed_date is not None
    assert debit is not None
    assert credit is not None
    if debit > 0:
        amount = debit
        transaction_type = "expense"
    else:
        amount = credit
        transaction_type = "income"

    return {
        "date": parsed_date.isoformat(),
        "description": description,
        "amount": format(amount, ".2f"),
        "type": transaction_type,
        "category": "Uncategorized",
    }, []


def _parse_bank_amount(
    value: str,
    field: str,
) -> tuple[Decimal | None, list[str]]:
    normalized = value.strip()
    if not normalized:
        return Decimal("0"), []
    if "," in normalized:
        integer_part = normalized.split(".", maxsplit=1)[0]
        if not re.fullmatch(r"\d{1,3}(,\d{3})+", integer_part):
            return None, [f"{field} must be a valid number."]
        normalized = normalized.replace(",", "")

    try:
        amount = Decimal(normalized)
    except (InvalidOperation, ValueError):
        return None, [f"{field} must be a valid number."]

    if not amount.is_finite():
        return None, [f"{field} must be a valid number."]
    if amount < 0:
        return None, [f"{field} cannot be negative."]
    if amount.as_tuple().exponent < -2:
        return None, [f"{field} must have no more than two decimal places."]
    if len(amount.as_tuple().digits) > 12:
        return None, [f"{field} must have no more than 12 digits."]
    return amount, []


def _validate_record(raw: dict[str, str]) -> tuple[dict[str, Any], list[str]]:
    errors = []

    raw_date = raw.get("date", "").strip()
    parsed_date = _parse_date(raw_date)
    if parsed_date is None:
        errors.append("Date must be a valid date (YYYY-MM-DD, DD/MM/YYYY, or MM/DD/YYYY).")

    description = raw.get("description", "").strip()
    if not description:
        errors.append("Description is required.")
    elif len(description) > 200:
        errors.append("Description must be 200 characters or fewer.")

    amount_text = raw.get("amount", "").strip()
    try:
        amount = Decimal(amount_text)
    except (InvalidOperation, ValueError):
        amount = None
    if amount is None or not amount.is_finite():
        errors.append("Amount must be a valid number.")
    elif amount <= 0:
        errors.append("Amount must be greater than zero.")
    elif amount.as_tuple().exponent < -2:
        errors.append("Amount must have no more than two decimal places.")
    elif len(amount.as_tuple().digits) > 12:
        errors.append("Amount must have no more than 12 digits.")

    transaction_type = raw.get("type", "").strip().casefold()
    if transaction_type not in {"income", "expense"}:
        errors.append("Type must be income or expense.")

    category = raw.get("category", "").strip() or "Uncategorized"
    if len(category) > 100:
        errors.append("Category must be 100 characters or fewer.")

    if errors:
        return {}, errors
    assert parsed_date is not None
    assert amount is not None
    return {
        "date": parsed_date.isoformat(),
        "description": description,
        "amount": format(amount, ".2f"),
        "type": transaction_type,
        "category": category,
    }, []


def _parse_date(value: str) -> date | None:
    if not value:
        return None
    try:
        return date.fromisoformat(value)
    except ValueError:
        pass
    for date_format in ("%d/%m/%Y", "%m/%d/%Y", "%d-%m-%Y"):
        try:
            return datetime.strptime(value, date_format).date()
        except ValueError:
            continue
    return None


def read_transactions_csv(file_path: str) -> list[dict]:
    path = Path(file_path)
    with path.open("rb") as source:
        content = source.read(MAX_CSV_BYTES + 1)
    preview = preview_transactions_csv(content)
    if preview["invalid_rows"]:
        first_error = preview["invalid_rows"][0]
        reason = "; ".join(first_error["errors"])
        raise ValueError(f"Invalid CSV row {first_error['row_number']}: {reason}")
    return [
        {key: value for key, value in row.items() if key != "row_number"}
        for row in preview["valid_rows"]
    ]
