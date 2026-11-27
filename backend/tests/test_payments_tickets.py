
"""
SmartTrip Ethiopia — Payment and Ticket API Tests
=================================================

Purpose
-------
Contract and security-oriented tests for payment and electronic-ticket
API endpoints exposed by the FastAPI application.

Design principles
-----------------
- Uses the real FastAPI application's OpenAPI contract.
- Does not contact real payment providers.
- Does not submit payment or ticket-creation transactions.
- Does not modify the PostgreSQL database.
- Discovers endpoint paths dynamically rather than assuming URL prefixes.
- Provides clear failures when expected API routes are missing.

Run from the backend directory:
    python -m pytest tests/test_payments_tickets.py -v

Important:
These are API-contract tests. Transaction-level tests for payment processing,
ticket issuance, refunds, and database persistence should be added after the
actual service and endpoint contracts are verified.
"""

from __future__ import annotations

import json
from collections import Counter
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.main import app


# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

PAYMENT_KEYWORDS = ("payment", "payments", "refund", "transaction")
TICKET_KEYWORDS = ("ticket", "tickets", "e-ticket", "eticket")

HTTP_METHODS = {
    "get",
    "post",
    "put",
    "patch",
    "delete",
    "options",
    "head",
    "trace",
}

SAFE_HTTP_METHODS = {"get", "head", "options"}


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def fastapi_app() -> FastAPI:
    """Return the application's actual FastAPI instance."""
    assert isinstance(app, FastAPI), (
        "app.main.app must be a FastAPI instance. "
        "Check the application import and app initialization."
    )
    return app


@pytest.fixture(scope="module")
def api_client(fastapi_app: FastAPI) -> TestClient:
    """
    Build a test client without entering a lifespan context explicitly.

    Avoiding an explicit lifespan context helps prevent this fixture from
    deliberately triggering startup jobs or external service initialization.
    Individual requests should still be reviewed before adding integration
    tests that may access a real database or external service.
    """
    return TestClient(fastapi_app, raise_server_exceptions=True)


@pytest.fixture(scope="module")
def openapi_schema(fastapi_app: FastAPI) -> dict[str, Any]:
    """Return the generated OpenAPI schema."""
    schema = fastapi_app.openapi()

    assert isinstance(schema, dict), (
        "FastAPI did not generate a valid OpenAPI schema."
    )
    assert isinstance(schema.get("paths"), dict), (
        "OpenAPI schema is missing its paths object."
    )

    return schema


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _matching_paths(
    schema: dict[str, Any],
    keywords: tuple[str, ...],
) -> dict[str, Any]:
    """Find OpenAPI paths related to the specified resource keywords."""
    paths = schema.get("paths", {})

    return {
        path: path_item
        for path, path_item in paths.items()
        if any(keyword in path.lower() for keyword in keywords)
    }


def _operations(path_item: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Return only valid HTTP operation definitions for a path."""
    return {
        method.lower(): operation
        for method, operation in path_item.items()
        if method.lower() in HTTP_METHODS
        and isinstance(operation, dict)
    }


def _all_operations(schema: dict[str, Any]) -> list[tuple[str, str, dict[str, Any]]]:
    """Flatten all OpenAPI operations into path/method/operation tuples."""
    result: list[tuple[str, str, dict[str, Any]]] = []

    for path, path_item in schema.get("paths", {}).items():
        if not isinstance(path_item, dict):
            continue

        for method, operation in _operations(path_item).items():
            result.append((path, method, operation))

    return result


def _request_body_schema(operation: dict[str, Any]) -> dict[str, Any] | None:
    """Extract the JSON request-body schema when one is documented."""
    request_body = operation.get("requestBody")

    if not isinstance(request_body, dict):
        return None

    content = request_body.get("content", {})
    if not isinstance(content, dict):
        return None

    json_content = content.get("application/json", {})
    if not isinstance(json_content, dict):
        return None

    schema = json_content.get("schema")
    return schema if isinstance(schema, dict) else None


def _response_status_codes(operation: dict[str, Any]) -> set[str]:
    """Return documented response status codes for an operation."""
    responses = operation.get("responses", {})

    if not isinstance(responses, dict):
        return set()

    return {str(status) for status in responses}


# ---------------------------------------------------------------------------
# Application and OpenAPI contract
# ---------------------------------------------------------------------------

def test_application_is_a_fastapi_instance(fastapi_app: FastAPI) -> None:
    """The test suite must be connected to the real application."""
    assert fastapi_app.title, "The FastAPI application should have a title."


def test_openapi_schema_has_paths(
    openapi_schema: dict[str, Any],
) -> None:
    """The application should expose documented API routes."""
    assert openapi_schema["paths"], "No API paths were found in OpenAPI."


def test_openapi_paths_have_valid_operation_definitions(
    openapi_schema: dict[str, Any],
) -> None:
    """Every documented HTTP operation should have a valid definition."""
    for path, path_item in openapi_schema["paths"].items():
        assert isinstance(path, str) and path.startswith("/"), (
            f"Invalid API path: {path!r}"
        )
        assert isinstance(path_item, dict), (
            f"OpenAPI path item must be a dictionary: {path}"
        )

        for method, operation in _operations(path_item).items():
            assert isinstance(operation, dict), (
                f"Invalid operation definition: {method.upper()} {path}"
            )
            assert operation.get("responses"), (
                f"Operation has no documented responses: "
                f"{method.upper()} {path}"
            )


@pytest.mark.parametrize(
    ("resource_name", "keywords"),
    [
        ("payment", PAYMENT_KEYWORDS),
        ("ticket", TICKET_KEYWORDS),
    ],
)
def test_payment_and_ticket_routes_are_documented(
    openapi_schema: dict[str, Any],
    resource_name: str,
    keywords: tuple[str, ...],
) -> None:
    """
    Require payment and ticket routes to be discoverable in OpenAPI.

    If your application uses a different route naming convention, update the
    corresponding keyword tuple instead of hardcoding endpoint URLs.
    """
    matches = _matching_paths(openapi_schema, keywords)

    assert matches, (
        f"No {resource_name} API paths were found in the OpenAPI schema. "
        f"Check app/api/{resource_name}s.py and router registration in "
        f"app/main.py."
    )


def test_payment_routes_expose_at_least_one_http_operation(
    openapi_schema: dict[str, Any],
) -> None:
    """Payment paths must expose at least one documented HTTP method."""
    paths = _matching_paths(openapi_schema, PAYMENT_KEYWORDS)

    assert paths, "No payment-related API paths were found."

    operations = [
        (path, method)
        for path, item in paths.items()
        for method in _operations(item)
    ]

    assert operations, "Payment paths contain no HTTP operations."


def test_ticket_routes_expose_at_least_one_http_operation(
    openapi_schema: dict[str, Any],
) -> None:
    """Ticket paths must expose at least one documented HTTP method."""
    paths = _matching_paths(openapi_schema, TICKET_KEYWORDS)

    assert paths, "No ticket-related API paths were found."

    operations = [
        (path, method)
        for path, item in paths.items()
        for method in _operations(item)
    ]

    assert operations, "Ticket paths contain no HTTP operations."


def test_all_operations_document_responses(
    openapi_schema: dict[str, Any],
) -> None:
    """All API operations should declare response information."""
    operations = _all_operations(openapi_schema)

    assert operations, "No HTTP operations were found."

    for path, method, operation in operations:
        assert _response_status_codes(operation), (
            f"Missing response definitions for {method.upper()} {path}"
        )


def test_operation_ids_are_unique_when_present(
    openapi_schema: dict[str, Any],
) -> None:
    """Explicit operation IDs should not be duplicated."""
    operation_ids = [
        operation["operationId"]
        for _, _, operation in _all_operations(openapi_schema)
        if operation.get("operationId")
    ]

    duplicates = {
        operation_id: count
        for operation_id, count in Counter(operation_ids).items()
        if count > 1
    }

    assert not duplicates, (
        f"Duplicate OpenAPI operation IDs detected: {duplicates}"
    )


# ---------------------------------------------------------------------------
# Request and response contract quality
# ---------------------------------------------------------------------------

def test_documented_json_request_bodies_have_schemas(
    openapi_schema: dict[str, Any],
) -> None:
    """
    JSON request bodies should include a schema.

    This checks documentation only; it does not send a request or execute a
    payment operation.
    """
    for path, method, operation in _all_operations(openapi_schema):
        request_body = operation.get("requestBody")

        if not isinstance(request_body, dict):
            continue

        content = request_body.get("content", {})
        if not isinstance(content, dict):
            continue

        if "application/json" not in content:
            continue

        schema = _request_body_schema(operation)

        assert schema is not None, (
            f"JSON request body lacks a schema: {method.upper()} {path}"
        )


def test_documented_responses_have_valid_structure(
    openapi_schema: dict[str, Any],
) -> None:
    """Response definitions should have the expected OpenAPI structure."""
    for path, method, operation in _all_operations(openapi_schema):
        responses = operation.get("responses", {})

        assert isinstance(responses, dict), (
            f"Invalid responses object: {method.upper()} {path}"
        )

        for status_code, response in responses.items():
            assert isinstance(response, dict), (
                f"Invalid response definition for "
                f"{method.upper()} {path}, status {status_code}"
            )

            assert "description" in response, (
                f"Response description is missing for "
                f"{method.upper()} {path}, status {status_code}"
            )


def test_payment_and_ticket_operations_have_descriptions_or_summaries(
    openapi_schema: dict[str, Any],
) -> None:
    """
    Payment and ticket operations should be understandable to API consumers.

    This is a documentation-quality check, not a payment execution test.
    """
    relevant_paths = {
        **_matching_paths(openapi_schema, PAYMENT_KEYWORDS),
        **_matching_paths(openapi_schema, TICKET_KEYWORDS),
    }

    assert relevant_paths, "No payment or ticket routes were discovered."

    missing_documentation: list[str] = []

    for path, path_item in relevant_paths.items():
        for method, operation in _operations(path_item).items():
            if not (
                operation.get("summary")
                or operation.get("description")
            ):
                missing_documentation.append(f"{method.upper()} {path}")

    assert not missing_documentation, (
        "Payment/ticket operations need a summary or description: "
        + ", ".join(missing_documentation)
    )


# ---------------------------------------------------------------------------
# Security documentation checks
# ---------------------------------------------------------------------------

def test_security_definitions_are_well_formed(
    openapi_schema: dict[str, Any],
) -> None:
    """Validate the structure of OpenAPI security schemes when present."""
    components = openapi_schema.get("components", {})
    assert isinstance(components, dict)

    schemes = components.get("securitySchemes", {})
    assert isinstance(schemes, dict)

    for scheme_name, scheme in schemes.items():
        assert isinstance(scheme, dict), (
            f"Invalid security scheme: {scheme_name}"
        )
        assert scheme.get("type"), (
            f"Security scheme has no type: {scheme_name}"
        )


def test_payment_and_ticket_write_operations_are_reviewable(
    openapi_schema: dict[str, Any],
) -> None:
    """
    Ensure payment/ticket write operations can be identified for security
    review. This test does not assume that every operation uses the same
    authentication mechanism.
    """
    relevant_paths = {
        **_matching_paths(openapi_schema, PAYMENT_KEYWORDS),
        **_matching_paths(openapi_schema, TICKET_KEYWORDS),
    }

    assert relevant_paths, "No payment or ticket routes were discovered."

    write_operations = [
        (path, method, operation)
        for path, path_item in relevant_paths.items()
        for method, operation in _operations(path_item).items()
        if method in {"post", "put", "patch", "delete"}
    ]

    assert write_operations, (
        "No payment/ticket write operations were documented. "
        "Verify that the relevant routers are registered."
    )

    # Record whether security is declared at the operation or global level.
    # We intentionally do not assert that security must be present here,
    # because the correct policy depends on each endpoint's intended access.
    global_security = openapi_schema.get("security", [])

    for path, method, operation in write_operations:
        operation_security = operation.get("security", global_security)

        assert isinstance(operation_security, list), (
            f"Invalid security declaration for {method.upper()} {path}"
        )


# ---------------------------------------------------------------------------
# Safe HTTP smoke checks
# ---------------------------------------------------------------------------

def test_openapi_document_is_served(api_client: TestClient) -> None:
    """
    Verify that the application's OpenAPI document can be served.

    This request does not create bookings, payments, or tickets.
    """
    response = api_client.get("/openapi.json")

    assert response.status_code == 200, (
        f"Expected OpenAPI HTTP 200, received {response.status_code}."
    )

    body = response.json()
    assert isinstance(body, dict)
    assert isinstance(body.get("paths"), dict)


def test_openapi_response_is_valid_json(api_client: TestClient) -> None:
    """Ensure the served OpenAPI response is parseable JSON."""
    response = api_client.get("/openapi.json")

    assert response.status_code == 200

    try:
        parsed = json.loads(response.text)
    except json.JSONDecodeError as exc:
        pytest.fail(f"OpenAPI endpoint returned invalid JSON: {exc}")

    assert isinstance(parsed, dict)


def test_openapi_response_matches_application_schema(
    api_client: TestClient,
    openapi_schema: dict[str, Any],
) -> None:
    """The served API document should describe the current application."""
    response = api_client.get("/openapi.json")

    assert response.status_code == 200

    served_schema = response.json()

    assert served_schema.get("openapi") == openapi_schema.get("openapi")
    assert set(served_schema.get("paths", {})) == set(
        openapi_schema.get("paths", {})
    )


# ---------------------------------------------------------------------------
# Route inventory — diagnostic helper
# ---------------------------------------------------------------------------

def test_payment_and_ticket_route_inventory_is_nonempty(
    openapi_schema: dict[str, Any],
) -> None:
    """
    Check that the combined payment/ticket API inventory is nonempty.

    Detailed inventory is included in assertion output to simplify debugging.
    """
    payment_paths = _matching_paths(openapi_schema, PAYMENT_KEYWORDS)
    ticket_paths = _matching_paths(openapi_schema, TICKET_KEYWORDS)

    inventory = {
        "payments": {
            path: sorted(_operations(item))
            for path, item in payment_paths.items()
        },
        "tickets": {
            path: sorted(_operations(item))
            for path, item in ticket_paths.items()
        },
    }

    assert payment_paths and ticket_paths, (
        "Expected both payment and ticket API routes. "
        "Discovered inventory:\n"
        + json.dumps(inventory, indent=2, sort_keys=True)
    )
