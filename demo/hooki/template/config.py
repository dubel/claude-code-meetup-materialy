import os


def database_url() -> str:
    """The database URL comes ONLY from an environment variable (see .env.example)."""
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is not set — copy .env.example to .env and fill it in")
    return url
