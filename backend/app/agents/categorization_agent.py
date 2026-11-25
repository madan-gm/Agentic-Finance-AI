import json
import logging
import math

from app.agents.base_agent import BaseAgent
from app.config import settings
from app.services.ai_service import generate_categorization_response
from app.services.categorization import CATEGORIES, categorize_with_confidence

logger = logging.getLogger(__name__)


class CategorizationAgent(BaseAgent):
    name = "categorization"

    def run(self, context: dict) -> dict:
        description = context.get("description", "")
        if not isinstance(description, str):
            description = ""

        transaction_type = context.get("type")
        if not isinstance(transaction_type, str):
            transaction_type = None

        rule_result = categorize_with_confidence(description, transaction_type)
        rule_category = rule_result["category"]
        rule_confidence = rule_result["confidence"]
        if (
            rule_category != "Uncategorized"
            and isinstance(rule_confidence, (int, float))
            and not isinstance(rule_confidence, bool)
            and rule_confidence >= settings.categorization_confidence_threshold
        ):
            return {
                "agent": self.name,
                "category": rule_category,
                "confidence": rule_confidence,
                "method": "rule_based",
                "reason": "Matched deterministic transaction-description rules.",
            }

        if not description.strip() or transaction_type not in ("income", "expense"):
            return self._fallback("Insufficient transaction details.")

        try:
            response_text = generate_categorization_response(
                description,
                transaction_type,
            )
        except Exception as error:
            reason = (
                "Gemini request timed out."
                if self._is_timeout(error)
                else "Gemini request failed."
            )
            logger.warning(
                "Gemini categorization unavailable (%s).",
                type(error).__name__,
            )
            return self._fallback(reason)

        try:
            result = json.loads(response_text)
        except (json.JSONDecodeError, TypeError):
            return self._fallback("Gemini returned invalid JSON.")

        if not isinstance(result, dict):
            return self._fallback("Gemini returned an invalid response.")

        category = result.get("category")
        if not isinstance(category, str) or category not in CATEGORIES:
            return self._fallback("Gemini returned an unsupported category.")

        confidence = result.get("confidence")
        if (
            isinstance(confidence, bool)
            or not isinstance(confidence, (int, float))
            or not math.isfinite(confidence)
            or not 0 <= confidence <= 1
        ):
            return self._fallback("Gemini returned an invalid confidence score.")

        reason = result.get("reason")
        if not isinstance(reason, str) or not reason.strip():
            return self._fallback("Gemini returned an invalid reason.")
        reason = reason.strip()[:500]

        if confidence < settings.gemini_confidence_threshold:
            return self._fallback("Gemini confidence was below the acceptance threshold.")
        if category == "Uncategorized":
            return self._fallback(reason)

        return {
            "agent": self.name,
            "category": category,
            "confidence": confidence,
            "method": "gemini",
            "reason": reason,
        }

    @staticmethod
    def _is_timeout(error: Exception) -> bool:
        return any(
            "timeout" in error_type.__name__.casefold()
            for error_type in type(error).__mro__
        )

    def _fallback(self, reason: str) -> dict:
        return {
            "agent": self.name,
            "category": "Uncategorized",
            "confidence": 0.0,
            "method": "fallback",
            "reason": reason,
        }
