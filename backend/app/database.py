
"""
SmartTrip Ethiopia — Database Infrastructure
=============================================

Responsibilities:
- SQLAlchemy engine and connection pooling
- Declarative ORM base
- Request-scoped database sessions
- Transaction-safe session management
- PostgreSQL and PostGIS health checks
- Graceful connection-pool cleanup

Database: PostgreSQL 18 + PostGIS
Driver:   psycopg 3
ORM:      SQLAlchemy 2.x
"""

from collections.abc import Generator, Iterator
from contextlib import contextmanager
from typing import Any

from sqlalchemy import Engine, create_engine, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.config import settings


# =========================================================
# 1. DATABASE ENGINE
# =========================================================

# Configuration is supplied by the existing config.py.
# The engine manages pooled connections to PostgreSQL.

engine: Engine = create_engine(
    settings.database_url,
    **settings.sqlalchemy_engine_options,
)


# =========================================================
# 2. SESSION FACTORY
# =========================================================

SessionLocal = sessionmaker(
    bind=engine,
    class_=Session,
    autoflush=False,
    autocommit=False,
    expire_on_commit=False,
)


# =========================================================
# 3. DECLARATIVE MODEL BASE
# =========================================================

class Base(DeclarativeBase):
    """
    Common base class for all SQLAlchemy ORM models.

    Application models should inherit from this class.
    This class does not create database tables automatically.
    """

    pass


# =========================================================
# 4. FASTAPI REQUEST-DEPENDENCY SESSION
# =========================================================

def get_db() -> Generator[Session, None, None]:
    """
    Provide a database session for a FastAPI request.

    The session is always closed after the request.
    Failed operations are rolled back before re-raising
    the original exception.
    """

    db = SessionLocal()

    try:
        yield db

    except Exception:
        db.rollback()
        raise

    finally:
        db.close()


# =========================================================
# 5. EXPLICIT TRANSACTION CONTEXT
# =========================================================

@contextmanager
def transaction_scope() -> Iterator[Session]:
    """
    Manage a database transaction outside FastAPI routes.

    Successful work is committed.
    Failed work is rolled back and the error is re-raised.
    The session is closed in all cases.
    """

    with SessionLocal() as db:
        try:
            with db.begin():
                yield db

        except Exception:
            # SQLAlchemy's transaction context rolls back
            # an unsuccessful transaction automatically.
            raise


# =========================================================
# 6. POSTGRESQL CONNECTION HEALTH
# =========================================================

def check_database_connection() -> bool:
    """
    Test basic PostgreSQL connectivity.

    Returns:
        True if a simple query succeeds; otherwise False.
    """

    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))

        return True

    except SQLAlchemyError:
        return False


# =========================================================
# 7. POSTGIS HEALTH CHECK
# =========================================================

def check_postgis_connection() -> dict[str, Any]:
    """
    Verify that PostGIS is installed and accessible.

    Raises:
        SQLAlchemyError if the database cannot be queried
        or PostGIS is unavailable.
    """

    with engine.connect() as connection:
        result = connection.execute(
            text("SELECT PostGIS_Full_Version()")
        )

        version = result.scalar_one()

    return {
        "available": True,
        "version": version,
    }


# =========================================================
# 8. DATABASE HEALTH SUMMARY
# =========================================================

def get_database_health() -> dict[str, Any]:
    """
    Return a safe database health summary.

    Detailed exception messages are intentionally not
    returned to API clients.
    """

    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))

        return {
            "status": "healthy",
            "database": "postgresql",
            "connected": True,
        }

    except SQLAlchemyError:
        return {
            "status": "unhealthy",
            "database": "postgresql",
            "connected": False,
        }


# =========================================================
# 9. CONNECTION-POOL CLEANUP
# =========================================================

def dispose_database_engine() -> None:
    """
    Dispose of pooled connections when shutting down.

    Call this during application shutdown when appropriate.
    """

    engine.dispose()
