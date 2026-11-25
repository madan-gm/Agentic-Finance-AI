import re
import unicodedata

CATEGORIES = (
    "Food",
    "Transport",
    "Shopping",
    "Education",
    "Housing",
    "Healthcare",
    "Entertainment",
    "Bills",
    "Salary",
    "Freelance",
    "Investment Income",
    "Other",
    "Uncategorized",
)

_EXPENSE_KEYWORDS = {
    "Food": (
        "grocery",
        "groceries",
        "supermarket",
        "restaurant",
        "cafe",
        "coffee shop",
        "food",
        "takeaway",
        "takeout",
        "lunch",
        "dinner",
        "breakfast",
        "bakery",
        "pizza",
    ),
    "Transport": (
        "bus",
        "metro",
        "taxi",
        "uber",
        "ola",
        "train",
        "flight ticket",
        "fuel",
        "petrol",
        "diesel",
        "parking",
        "toll",
    ),
    "Shopping": (
        "amazon",
        "shopping",
        "clothing",
        "apparel",
        "online order",
        "electronics",
    ),
    "Education": (
        "tuition",
        "school fees",
        "college fees",
        "university fees",
        "course",
        "education",
        "textbook",
    ),
    "Housing": (
        "rent",
        "mortgage",
        "lease payment",
        "house rent",
        "property maintenance",
        "home repair",
    ),
    "Healthcare": (
        "pharmacy",
        "doctor",
        "clinic",
        "hospital",
        "medical",
        "medicine",
        "dentist",
        "prescription",
        "healthcare",
    ),
    "Entertainment": (
        "movie",
        "cinema",
        "streaming",
        "netflix",
        "concert",
        "theatre",
        "theater",
        "video game",
        "gaming",
        "music subscription",
    ),
    "Bills": (
        "electricity",
        "electric bill",
        "water bill",
        "internet bill",
        "phone bill",
        "utility bill",
        "utilities",
        "broadband",
        "mobile bill",
        "gas bill",
    ),
}

_INCOME_KEYWORDS = {
    "Salary": ("salary", "payroll", "wages", "paycheck", "pay cheque"),
    "Freelance": (
        "freelance",
        "freelancer",
        "contract work",
        "consulting invoice",
        "project invoice",
    ),
    "Investment Income": (
        "investment income",
        "dividend",
        "interest income",
        "capital gains",
        "mutual fund return",
        "stock sale proceeds",
    ),
}


def normalize_description(description: str) -> str:
    normalized = unicodedata.normalize("NFKC", description).casefold()
    return " ".join(re.findall(r"[^\W_]+", normalized, flags=re.UNICODE))


def categorize_with_confidence(
    description: str,
    transaction_type: str | None = None,
) -> dict[str, str | float]:
    normalized = normalize_description(description)
    if not normalized:
        return {
            "category": "Uncategorized",
            "confidence": 0.0,
            "method": "fallback",
        }

    transaction_type = (transaction_type or "").casefold()
    if transaction_type == "income":
        keyword_map = _INCOME_KEYWORDS
    elif transaction_type == "expense":
        keyword_map = _EXPENSE_KEYWORDS
    else:
        keyword_map = {**_EXPENSE_KEYWORDS, **_INCOME_KEYWORDS}

    padded_description = f" {normalized} "
    matched_categories = {
        category
        for category, keywords in keyword_map.items()
        if any(
            f" {normalize_description(keyword)} " in padded_description
            for keyword in keywords
        )
    }

    if len(matched_categories) == 1:
        return {
            "category": matched_categories.pop(),
            "confidence": 0.9,
            "method": "keyword",
        }

    if len(matched_categories) > 1:
        return {
            "category": "Uncategorized",
            "confidence": 0.0,
            "method": "ambiguous",
        }

    return {
        "category": "Uncategorized",
        "confidence": 0.0,
        "method": "fallback",
    }


def categorize(description: str, transaction_type: str | None = None) -> str:
    result = categorize_with_confidence(description, transaction_type)
    return str(result["category"])
