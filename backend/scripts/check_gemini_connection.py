import sys
from pathlib import Path

backend_root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(backend_root))

from google import genai
from google.genai import types

from app.config import settings


def main() -> int:
    if not settings.gemini_api_key:
        print(
            "Gemini connectivity check failed: GEMINI_API_KEY is not configured.",
            file=sys.stderr,
        )
        return 1

    timeout_ms = max(1, round(settings.gemini_timeout_seconds * 1000))
    try:
        with genai.Client(
            api_key=settings.gemini_api_key,
            http_options=types.HttpOptions(timeout=timeout_ms),
        ) as client:
            response = client.models.generate_content(
                model=settings.gemini_model,
                contents="Reply with exactly: OK",
                config=types.GenerateContentConfig(max_output_tokens=8),
            )
        if not response.text:
            raise ValueError("Gemini returned an empty response.")
    except Exception as error:
        print(
            f"Gemini connectivity check failed ({type(error).__name__}).",
            file=sys.stderr,
        )
        return 1

    print("Gemini connectivity check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
