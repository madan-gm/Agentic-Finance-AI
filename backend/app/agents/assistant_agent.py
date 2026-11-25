import logging
from decimal import Decimal, InvalidOperation

from app.agents.base_agent import BaseAgent
from app.services.ai_service import contains_credentials, generate_explanation

logger = logging.getLogger(__name__)


class AssistantAgent(BaseAgent):
    name = "assistant"

    def run(self, context: dict) -> dict:
        message = context.get("message", "")
        normalized = message.casefold() if isinstance(message, str) else ""
        analysis = context.get("analysis")
        analysis = analysis if isinstance(analysis, dict) else {}
        budget = context.get("budget")
        budget = budget if isinstance(budget, dict) else {}
        savings = context.get("savings")
        savings = savings if isinstance(savings, dict) else {}
        monitoring = context.get("monitoring")
        monitoring = monitoring if isinstance(monitoring, dict) else {}
        errors = context.get("agent_errors")
        errors = set(errors) if isinstance(errors, list) else set()

        if any(
            term in normalized
            for term in (
                "forecast",
                "predict",
                "next month",
                "next-month",
                "financial position",
            )
        ):
            answer = self._forecast_answer(savings, errors)
        elif any(word in normalized for word in ("budget", "limit", "overspend")):
            answer = self._budget_answer(budget, errors)
        elif any(
            word in normalized
            for word in ("save", "saving", "reduce", "cut", "lower", "spend less")
        ):
            answer = self._savings_answer(savings, analysis, errors)
        elif "alert" in normalized or "unusual" in normalized or "repeat" in normalized:
            answer = self._monitoring_answer(monitoring, errors)
        elif "highest" in normalized or "category" in normalized:
            answer = self._category_answer(analysis, errors)
        elif any(
            word in normalized
            for word in (
                "analy",
                "summary",
                "situation",
                "spend",
                "expense",
                "income",
                "balance",
                "financial",
            )
        ):
            answer = self._summary_answer(analysis, errors)
        else:
            answer = (
                "I can help analyze your spending, savings, category budgets, "
                "and unusual transactions. Ask a finance-related question to "
                "get an answer based on your recorded data."
            )

        explanation_context = {
            name: context[name]
            for name in ("analysis", "budget", "savings", "monitoring")
            if isinstance(context.get(name), dict)
        }
        if explanation_context:
            if contains_credentials(normalized):
                logger.info(
                    "Using deterministic fallback; credential-like input was withheld from Gemini."
                )
            else:
                try:
                    explanation = generate_explanation(message, explanation_context)
                    if not isinstance(explanation, str) or not explanation.strip():
                        raise ValueError("Gemini returned no explanation.")
                    answer = f"{explanation.strip()}\n\n{answer}"
                    logger.warning("GEMINI STATUS: Explanation generated successfully.")
                except Exception as error:
                    logger.warning(
                        "GEMINI STATUS: Deterministic fallback used. Error type: %s",
                        type(error).__name__,
                    )

        return {"agent": self.name, "answer": answer}

    @classmethod
    def _forecast_answer(cls, savings: dict, errors: set[str]) -> str:
        if "analysis" in errors or "savings" in errors:
            return "Your next-month savings forecast is temporarily unavailable. Please try again."

        forecast = savings.get("next_month_forecast")
        if not isinstance(forecast, dict):
            return "There is not enough completed historical data to provide a next-month savings forecast."

        months_used = forecast.get("historical_months_used")
        months_used = months_used if isinstance(months_used, int) else 0
        required_months = forecast.get("required_historical_months")
        required_months = (
            required_months
            if isinstance(required_months, int) and required_months > 0
            else 3
        )
        if forecast.get("forecast_status") == "insufficient_history":
            return (
                "I can't provide a reliable next-month savings forecast yet. "
                f"I found {months_used} completed historical month(s); "
                f"{required_months} are required. The current incomplete month "
                "is excluded."
            )
        if forecast.get("forecast_status") != "available" or not forecast.get(
            "is_available"
        ):
            missing = forecast.get("missing_data")
            missing = (
                [item for item in missing if item in ("income", "expenses")]
                if isinstance(missing, list)
                else []
            )
            missing_text = " and ".join(missing) if missing else "income or expenses"
            return (
                "I can't provide a reliable next-month savings forecast because "
                f"recorded {missing_text} data is missing from the completed "
                f"historical months I reviewed ({months_used} month(s)). "
                "No forecast amounts have been estimated."
            )

        required_values = (
            "average_historical_monthly_income",
            "average_historical_monthly_expenses",
            "estimated_next_month_income",
            "estimated_next_month_expenses",
            "estimated_next_month_savings",
            "estimated_savings_rate",
        )
        if any(forecast.get(field) is None for field in required_values):
            return (
                "I can't provide a reliable next-month savings forecast because "
                "the historical data is incomplete. No forecast amounts have "
                "been estimated."
            )

        average_income = cls._amount(
            forecast["average_historical_monthly_income"]
        )
        average_expenses = cls._amount(
            forecast["average_historical_monthly_expenses"]
        )
        estimated_income = cls._amount(forecast["estimated_next_month_income"])
        estimated_expenses = cls._amount(
            forecast["estimated_next_month_expenses"]
        )
        estimated_savings = cls._amount(
            forecast["estimated_next_month_savings"]
        )
        savings_rate = cls._amount(forecast["estimated_savings_rate"])
        return (
            f"Using the last {months_used} available completed months (the "
            "current incomplete month is excluded), average monthly income was "
            f"{cls._money(average_income)} and average monthly expenses were "
            f"{cls._money(average_expenses)}. Estimated next-month income is "
            f"{cls._money(estimated_income)}, expenses are "
            f"{cls._money(estimated_expenses)}, and savings are "
            f"{cls._money(estimated_savings)} ({savings_rate:.2f}% savings "
            "rate). This is an estimate based on recorded history, not a guarantee."
        )

    @classmethod
    def _summary_answer(cls, analysis: dict, errors: set[str]) -> str:
        if "analysis" in errors:
            return "Your financial analysis is temporarily unavailable. Please try again."
        if not analysis.get("transaction_count"):
            return (
                "You don't have any valid recorded transactions yet. "
                "Add transactions to receive a personalized financial summary."
            )

        income = cls._amount(analysis.get("income_total"))
        expenses = cls._amount(analysis.get("expense_total"))
        balance = cls._amount(analysis.get("net_balance"))
        rate = cls._amount(analysis.get("savings_rate"))
        return (
            f"Across your recorded transactions, income is {cls._money(income)}, "
            f"expenses are {cls._money(expenses)}, and net balance is "
            f"{cls._money(balance)}. Your overall savings rate is {rate:.2f}%. "
            + cls._month_summary(analysis)
        )

    @classmethod
    def _category_answer(cls, analysis: dict, errors: set[str]) -> str:
        if "analysis" in errors:
            return "Your spending categories are temporarily unavailable. Please try again."
        if not analysis.get("transaction_count"):
            return "There are no valid recorded transactions to analyze yet."

        category = analysis.get("highest_spending_category")
        breakdown = analysis.get("category_breakdown")
        if not isinstance(category, str) or not isinstance(breakdown, dict):
            return "There is not enough categorized expense data to identify a highest-spending category."
        amount = cls._amount(breakdown.get(category))
        return (
            f"Your highest recorded spending category is {category}, "
            f"with total expenses of {cls._money(amount)}."
        )

    @classmethod
    def _savings_answer(
        cls,
        savings: dict,
        analysis: dict,
        errors: set[str],
    ) -> str:
        if "savings" in errors or "analysis" in errors:
            return "Your savings analysis is temporarily unavailable. Please try again."
        if not analysis.get("transaction_count"):
            return "There are no valid recorded transactions for savings analysis yet."

        monthly_savings = savings.get("monthly_savings")
        monthly_income = savings.get("monthly_income")
        if monthly_savings is None or monthly_income is None:
            answer = "Current-month savings information is unavailable from the recorded transaction dates."
        elif cls._amount(monthly_income) <= 0:
            answer = (
                "No current-month income is recorded. Your recorded current-month "
                f"expenses are {cls._money(cls._amount(savings.get('monthly_expenses')))}, "
                f"so net cash flow is {cls._money(cls._amount(monthly_savings))}."
            )
        else:
            answer = (
                f"Your current-month net savings are "
                f"{cls._money(cls._amount(monthly_savings))}, at a savings rate of "
                f"{cls._amount(savings.get('savings_rate')):.2f}% of recorded income."
            )

        goal = savings.get("monthly_savings_goal")
        goal_status = savings.get("savings_goal_status")
        if goal is not None and goal_status:
            answer += (
                f" Your supplied monthly savings goal is {cls._money(cls._amount(goal))}; "
                f"it is currently {goal_status} based on recorded transactions."
            )

        recommendations = savings.get("recommendations")
        if isinstance(recommendations, list) and recommendations:
            first = recommendations[0]
            if isinstance(first, dict):
                answer += (
                    f" A practical place to review is {first.get('category', 'your largest spending category')}: "
                    f"{first.get('recommendation', 'review discretionary expenses')} "
                    "This is a suggestion, not a guaranteed saving."
                )
        return answer

    @classmethod
    def _budget_answer(cls, budget: dict, errors: set[str]) -> str:
        if "budget" in errors:
            return "Your budget tracking is temporarily unavailable. Please try again."
        recommendations = budget.get("recommendations")
        if isinstance(recommendations, list) and recommendations:
            suggested = ", ".join(
                f"{item['category']}: "
                f"{cls._money(cls._amount(item.get('suggested_monthly_limit')))}"
                for item in recommendations[:3]
                if isinstance(item, dict) and isinstance(item.get("category"), str)
            )
            if suggested:
                return (
                    "Based on recorded history, suggested monthly limits are "
                    f"{suggested}. These are suggestions only and have not "
                    "changed any approved budgets."
                )
        entries = budget.get("budgets")
        if not isinstance(entries, list) or not entries:
            return "No category budgets or budgeted spending are available for this month."

        exceeded = [
            item
            for item in entries
            if isinstance(item, dict) and item.get("status") == "exceeded"
        ]
        if exceeded:
            summary = ", ".join(
                f"{item['category']} ({cls._money(cls._amount(item.get('actual_spending')))} "
                f"spent against {cls._money(cls._amount(item.get('budget_amount')))})"
                for item in exceeded
            )
            return f"These categories have exceeded their approved budgets: {summary}."

        warnings = budget.get("warnings")
        if isinstance(warnings, list) and warnings:
            summary = ", ".join(
                f"{item.get('category')} is {item.get('status')}"
                for item in warnings
                if isinstance(item, dict)
            )
            return f"Budget warnings for this month: {summary}."

        configured = [
            item
            for item in entries
            if isinstance(item, dict) and item.get("budget_amount") is not None
        ]
        if not configured:
            return "No approved category budgets are configured for this month."
        return "None of your configured category budgets have reached their warning threshold."

    @staticmethod
    def _monitoring_answer(monitoring: dict, errors: set[str]) -> str:
        if "monitoring" in errors:
            return "Financial alerts are temporarily unavailable. Please try again."
        alerts = monitoring.get("alerts")
        if not isinstance(alerts, list) or not alerts:
            if not monitoring.get("data_available"):
                return "There is no transaction history available to check for alerts."
            return "No unusual expenses, repeated spending patterns, or budget alerts were detected."
        descriptions = [
            str(item.get("reason") or item.get("type") or "Financial alert")
            for item in alerts
            if isinstance(item, dict)
        ]
        return "I found these alerts: " + " ".join(descriptions)

    @staticmethod
    def _month_summary(analysis: dict) -> str:
        monthly = analysis.get("monthly_savings")
        expenses = analysis.get("monthly_expenses")
        if monthly is None or expenses is None:
            return "Current-month totals are unavailable from the recorded transaction dates."
        income = analysis.get("monthly_income")
        income_text = (
            f" Recorded income this month is {AssistantAgent._money(AssistantAgent._amount(income))}."
            if income is not None
            else ""
        )
        return (
            f"This month, recorded expenses are "
            f"{AssistantAgent._money(AssistantAgent._amount(expenses))} and net savings are "
            f"{AssistantAgent._money(AssistantAgent._amount(monthly))}."
            f"{income_text}"
        )

    @staticmethod
    def _amount(value: object) -> Decimal:
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, ValueError, TypeError):
            return Decimal("0.00")
        return amount if amount.is_finite() else Decimal("0.00")

    @staticmethod
    def _money(value: Decimal) -> str:
        return f"₹{value:,.2f}"
