"""Create the baseline transactions table.

Revision ID: 0000_baseline
Revises:

Fresh databases (e.g. a new Render/Neon/Supabase Postgres) have no
``transactions`` table, so 0001 failed with
``relation "transactions" does not exist``. This revision creates it when
missing and is a no-op on databases that already have it.
"""
from alembic import op

revision = "0000_baseline"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("CREATE EXTENSION IF NOT EXISTS pgcrypto")
    op.execute(
        """
        CREATE TABLE IF NOT EXISTS transactions (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            date DATE NOT NULL,
            description VARCHAR(200) NOT NULL,
            amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
            type VARCHAR(10) NOT NULL CHECK (type IN ('income', 'expense')),
            category VARCHAR(100) NOT NULL DEFAULT 'Uncategorized',
            created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
        )
        """
    )


def downgrade() -> None:
    raise RuntimeError(
        "Downgrading would drop all transactions; do it manually if intended."
    )
