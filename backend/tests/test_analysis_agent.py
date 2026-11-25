
from datetime import date

from app.agents.analysis_agent import AnalysisAgent


def test_analysis_agent_calculates_totals():
    agent = AnalysisAgent()

    result = agent.run({
        "transactions": [
            {
                "type": "income",
                "amount": 30000,
                "category": "Salary",
                "date": date.today(),
            },
            {
                "type": "expense",
                "amount": 10000,
                "category": "Food",
                "date": date.today(),
            },
            {
                "type": "expense",
                "amount": 5000,
                "category": "Transport",
                "date": date.today(),
            },
        ]
    })

    assert result["income_total"] == 30000
    assert result["expense_total"] == 15000
    assert result["net_balance"] == 15000
    assert result["savings_rate"] == 50
    assert result["highest_spending_category"] == "Food"


def test_analysis_agent_handles_empty_transactions():
    agent = AnalysisAgent()

    result = agent.run({"transactions": []})

    assert result["income_total"] == 0
    assert result["expense_total"] == 0
    assert result["net_balance"] == 0
    assert result["category_breakdown"] == {}
