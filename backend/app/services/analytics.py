def summarize_transactions(transactions: list[dict]) -> dict:
    income = sum(float(t["amount"]) for t in transactions if t["type"] == "income")
    expenses = sum(float(t["amount"]) for t in transactions if t["type"] == "expense")
    return {"income": round(income, 2), "expenses": round(expenses, 2), "balance": round(income - expenses, 2)}
