import os

import pytest

# Force all test imports away from any developer-configured database.
os.environ["DATABASE_URL"] = "sqlite://"
os.environ["JWT_SECRET_KEY"] = "test-only-secret-key-not-for-deployment"
os.environ["ACCESS_TOKEN_EXPIRE_MINUTES"] = "60"


@pytest.fixture(autouse=True)
def disable_external_assistant_gemini(monkeypatch):
    from app.agents import assistant_agent

    monkeypatch.setattr(
        assistant_agent,
        "generate_explanation",
        lambda *_args, **_kwargs: "",
    )
