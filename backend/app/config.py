import os
from dotenv import load_dotenv

load_dotenv()

class Settings:
    app_name: str = os.getenv("APP_NAME", "Agentic Finance AI")
    api_prefix: str = os.getenv("API_PREFIX", "/api")
    gemini_api_key: str = os.getenv("GEMINI_API_KEY", "")
    gemini_model: str = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
    gemini_timeout_seconds: float = float(os.getenv("GEMINI_TIMEOUT_SECONDS", "60"))
    categorization_confidence_threshold: float = float(
        os.getenv("CATEGORIZATION_CONFIDENCE_THRESHOLD", "0.8")
    )
    gemini_confidence_threshold: float = float(
        os.getenv("GEMINI_CONFIDENCE_THRESHOLD", "0.85")
    )
    database_url: str = os.getenv("DATABASE_URL", "")
    jwt_secret_key: str = os.getenv("JWT_SECRET_KEY", "")
    access_token_expire_minutes: int = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES", "60"))
    cors_origins: list[str] = [
        item.strip() for item in os.getenv("CORS_ORIGINS", "http://localhost:58869,http://127.0.0.1:58869").split(",")
    ]

settings = Settings()
