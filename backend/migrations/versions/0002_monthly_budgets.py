"""Add user-owned monthly budgets.

Revision ID: 0002_monthly_budgets
Revises: 0001_user_auth
"""
from alembic import op
import sqlalchemy as sa


revision = "0002_monthly_budgets"
down_revision = "0001_user_auth"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_index(
        "ix_transactions_user_id",
        "transactions",
        ["user_id"],
        if_not_exists=True,
    )
    op.create_table(
        "budgets",
        sa.Column(
            "id",
            sa.Uuid(as_uuid=True),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
        sa.Column("user_id", sa.Uuid(as_uuid=True), nullable=False),
        sa.Column("year", sa.Integer(), nullable=False),
        sa.Column("month", sa.Integer(), nullable=False),
        sa.Column("category", sa.String(length=100), nullable=False),
        sa.Column("amount", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column(
            "is_approved",
            sa.Boolean(),
            server_default=sa.text("true"),
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.CheckConstraint("amount > 0", name="ck_budgets_amount_positive"),
        sa.CheckConstraint(
            "year >= 1900 AND year <= 9999",
            name="ck_budgets_year_range",
        ),
        sa.CheckConstraint(
            "month >= 1 AND month <= 12",
            name="ck_budgets_month_range",
        ),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name="fk_budgets_user_id_users",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_budgets_user_id", "budgets", ["user_id"])
    op.create_index(
        "uq_budgets_user_year_month_category",
        "budgets",
        [
            "user_id",
            "year",
            "month",
            sa.text("lower(category)"),
        ],
        unique=True,
    )


def downgrade() -> None:
    raise RuntimeError(
        "Downgrading would delete user budgets; back them up and remove the "
        "budgets table manually if data loss is explicitly intended."
    )
