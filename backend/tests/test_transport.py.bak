
"""
SmartTrip Ethiopia — Transport API Integration Tests
====================================================

Purpose:
    Validate the transport router, FastAPI application integration,
    OpenAPI documentation, HTTP routing, and request validation.

Testing principles:
    - Uses the real FastAPI application.
    - Does not create, update, or delete database records.
    - Avoids transport service calls in validation tests.
    - Does not inspect or expose environment variables or credentials.
    - Discovers registered transport paths instead of assuming a global prefix.
    - Uses descriptive assertions to simplify troubleshooting.

Run from the backend directory:
    python -m pytest tests/test_transport.py -v

Dependencies:
    fastapi
    httpx
    pytest
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Iterator
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.api import transport as transport_module
from app.main import app


# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

SUPPORTED_HTTP_METHODS = frozenset(
    {
        "GET",
        "POST",
        "PUT",
        "PATCH",
        "DELETE",
        "OPTIONS",
        "HEAD",
    }
)

OPENAPI_HTTP_METHODS = frozenset(
    {
        "get",
        "post",
        "put",
        "patch",
        "delete",
        "options",
        "head",
        "trace",
    }
)

UNKNOWN_TEST_PATH = "/__smarttrip_test_only__/unknown_transport_endpoint"


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def client() -> Iterator[TestClient]:
    """
    Provide an HTTP client for the actual FastAPI application.

    This fixture does not seed or clean up database records.
    Application lifespan handlers, if configured, still run normally.
    """
    with TestClient(app, raise_server_exceptions=True) as test_client:
        yield test_client


# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------

def _get_transport_router() -> Any:
    """Return the router declared in app.api.transport."""
    router = getattr(transport_module, "router", None)

    if router is None:
        pytest.fail(
            "app.api.transport does not expose an attribute named 'router'."
        )

    if not hasattr(router, "routes"):
        pytest.fail(
            "app.api.transport.router does not expose a routes collection."
        )

    return router


def _api_routes(routes: Any) -> list[APIRoute]:
    """Return only FastAPI routes with HTTP methods."""
    return [
        route
        for route in routes
        if isinstance(route, APIRoute) and route.methods
    ]


def _normalise_path(path: str) -> str:
    """Remove trailing slashes for consistent route comparisons."""
    if not path:
        return "/"

    return path.rstrip("/") or "/"


def _path_matches(documented_path: str, expected_path: str) -> bool:
    """
    Match paths while allowing an application-level prefix.

    For example:
        /transport/companies
        /api/v1/transport/companies
    """
    documented = _normalise_path(documented_path)
    expected = _normalise_path(expected_path)

    return (
        documented == expected
        or documented.endswith(expected)
    )


def _get_openapi_schema() -> dict[str, Any]:
    """Return the application's generated OpenAPI schema."""
    schema = app.openapi()

    assert isinstance(schema, dict), (
        "The generated OpenAPI schema must be a dictionary."
    )
    assert isinstance(schema.get("paths"), dict), (
        "The OpenAPI schema must contain a paths dictionary."
    )
    assert isinstance(schema.get("info"), dict), (
        "The OpenAPI schema must contain application metadata."
    )

    return schema


def _get_registered_route(
    router_route: APIRoute,
) -> APIRoute | None:
    """
    Find the corresponding route registered on the main application.

    Matching uses route name, HTTP methods, and compatible paths.
    This supports applications that add a prefix when including a router.
    """
    router_path = _normalise_path(router_route.path)
    router_methods = frozenset(router_route.methods or set())

    candidates = [
        route
        for route in _api_routes(app.routes)
        if route.name == router_route.name
        and frozenset(route.methods or set()) == router_methods
        and _path_matches(route.path, router_path)
    ]

    if not candidates:
        return None

    # Prefer the shortest matching path when prefixes are present.
    return min(candidates, key=lambda route: len(route.path))


def _find_application_path(path_suffix: str) -> str:
    """
    Find a registered application path by its ending.

    This avoids hardcoding an optional application prefix such as /api/v1.
    """
    expected = _normalise_path(path_suffix)

    matches = [
        route.path
        for route in _api_routes(app.routes)
        if _normalise_path(route.path).endswith(expected)
    ]

    if not matches:
        pytest.fail(
            f"Could not find a registered application route ending in "
            f"'{expected}'."
        )

    # Prefer an exact match; otherwise use the shortest prefixed path.
    exact_matches = [
        path
        for path in matches
        if _normalise_path(path) == expected
    ]

    if exact_matches:
        return exact_matches[0]

    return min(matches, key=len)


# ---------------------------------------------------------------------------
# Application configuration
# ---------------------------------------------------------------------------

def test_application_is_a_fastapi_instance() -> None:
    """The main application must be a configured FastAPI instance."""
    assert isinstance(app, FastAPI)
    assert isinstance(app.routes, list)
    assert app.routes, "The FastAPI application has no registered routes."


def test_transport_module_exposes_router() -> None:
    """The transport API module must expose its router."""
    router = _get_transport_router()

    assert router.routes, (
        "The transport router contains no registered routes."
    )


def test_transport_router_contains_http_endpoints() -> None:
    """The transport router must contain HTTP endpoints."""
    routes = _api_routes(_get_transport_router().routes)

    assert routes, (
        "No FastAPI HTTP endpoints were found in the transport router."
    )

    for route in routes:
        assert route.path.startswith("/")
        assert route.methods
        assert isinstance(route.name, str)
        assert route.name.strip()


def test_transport_endpoints_are_registered_in_main_application() -> None:
    """Every declared transport endpoint must be included in the main app."""
    router_routes = _api_routes(_get_transport_router().routes)

    missing_routes = [
        {
            "path": route.path,
            "name": route.name,
            "methods": sorted(route.methods or set()),
        }
        for route in router_routes
        if _get_registered_route(route) is None
    ]

    assert not missing_routes, (
        "Transport endpoints are missing from the main application: "
        f"{missing_routes}"
    )


def test_transport_route_names_are_nonempty() -> None:
    """Transport endpoints must have nonempty route names."""
    routes = _api_routes(_get_transport_router().routes)

    unnamed = [
        route.path
        for route in routes
        if not isinstance(route.name, str) or not route.name.strip()
    ]

    assert not unnamed, (
        f"Transport endpoints have missing names: {unnamed}"
    )


def test_transport_routes_use_supported_http_methods() -> None:
    """Declared transport routes must use recognised HTTP methods."""
    routes = _api_routes(_get_transport_router().routes)

    unsupported = [
        (route.path, method)
        for route in routes
        for method in (route.methods or set())
        if method not in SUPPORTED_HTTP_METHODS
    ]

    assert not unsupported, (
        f"Unexpected HTTP methods found: {unsupported}"
    )


# ---------------------------------------------------------------------------
# OpenAPI documentation
# ---------------------------------------------------------------------------

def test_openapi_schema_is_generated() -> None:
    """The application must generate a valid basic OpenAPI schema."""
    schema = _get_openapi_schema()

    assert schema["openapi"]
    assert schema["info"]
    assert schema["paths"]


def test_transport_endpoints_appear_in_openapi_schema() -> None:
    """Documentable transport routes must appear in the generated schema."""
    schema = _get_openapi_schema()
    documented_paths = schema["paths"]

    missing: list[str] = []

    for route in _api_routes(_get_transport_router().routes):
        if not route.include_in_schema:
            continue

        registered_route = _get_registered_route(route)

        if registered_route is None:
            missing.append(route.path)
            continue

        registered_path = _normalise_path(registered_route.path)

        found = any(
            _path_matches(path, registered_path)
            for path in documented_paths
        )

        if not found:
            missing.append(registered_route.path)

    assert not missing, (
        "Transport routes are missing from OpenAPI documentation: "
        f"{missing}"
    )


def test_documented_transport_operations_have_operation_ids() -> None:
    """Each documented transport HTTP operation should have an operation ID."""
    schema = _get_openapi_schema()
    missing: list[tuple[str, str]] = []

    for route in _api_routes(_get_transport_router().routes):
        if not route.include_in_schema:
            continue

        registered_route = _get_registered_route(route)

        if registered_route is None:
            continue

        path = _normalise_path(registered_route.path)
        path_item = schema["paths"].get(path)

        if not isinstance(path_item, dict):
            continue

        for method in registered_route.methods or set():
            operation = path_item.get(method.lower())

            if not isinstance(operation, dict):
                continue

            operation_id = operation.get("operationId")

            if not isinstance(operation_id, str) or not operation_id.strip():
                missing.append((method, path))

    assert not missing, (
        f"Documented transport operations lack operation IDs: {missing}"
    )


def test_openapi_operation_ids_are_unique() -> None:
    """Duplicate OpenAPI operation IDs should be detected."""
    schema = _get_openapi_schema()
    operation_ids: list[str] = []

    for path_item in schema["paths"].values():
        if not isinstance(path_item, dict):
            continue

        for method, operation in path_item.items():
            if method.lower() not in OPENAPI_HTTP_METHODS:
                continue

            if not isinstance(operation, dict):
                continue

            operation_id = operation.get("operationId")

            if isinstance(operation_id, str) and operation_id:
                operation_ids.append(operation_id)

    counts = Counter(operation_ids)

    duplicates = sorted(
        operation_id
        for operation_id, count in counts.items()
        if count > 1
    )

    assert not duplicates, (
        f"Duplicate OpenAPI operation IDs were detected: {duplicates}"
    )


def test_openapi_transport_paths_are_absolute() -> None:
    """Documented transport paths must begin with a forward slash."""
    schema = _get_openapi_schema()

    invalid_paths = [
        path
        for path in schema["paths"]
        if not isinstance(path, str) or not path.startswith("/")
    ]

    assert not invalid_paths, (
        f"Invalid OpenAPI paths were found: {invalid_paths}"
    )


# ---------------------------------------------------------------------------
# HTTP smoke tests
# ---------------------------------------------------------------------------

def test_openapi_endpoint_returns_json(client: TestClient) -> None:
    """The standard OpenAPI endpoint must return JSON successfully."""
    response = client.get("/openapi.json")

    assert response.status_code == 200, response.text
    assert response.headers.get("content-type", "").startswith(
        "application/json"
    )

    payload = response.json()

    assert isinstance(payload, dict)
    assert payload.get("openapi")
    assert isinstance(payload.get("paths"), dict)


def test_unknown_application_path_returns_404(
    client: TestClient,
) -> None:
    """A deliberately unknown path must return HTTP 404."""
    response = client.get(UNKNOWN_TEST_PATH)

    assert response.status_code == 404, (
        "An unknown test-only URL should return 404, "
        f"but returned {response.status_code}."
    )


def test_transport_companies_reject_invalid_page(
    client: TestClient,
) -> None:
    """
    Invalid pagination must be rejected before business logic runs.

    This test expects page numbers to have a minimum value of one.
    """
    path = _find_application_path("/transport/companies")
    response = client.get(path, params={"page": 0})

    assert response.status_code == 422, (
        "A page value of zero should be rejected with HTTP 422. "
        f"Received {response.status_code}: {response.text}"
    )


def test_transport_companies_reject_excessive_page_size(
    client: TestClient,
) -> None:
    """A page size above the documented maximum must be rejected."""
    path = _find_application_path("/transport/companies")
    response = client.get(path, params={"page_size": 101})

    assert response.status_code == 422, (
        "A page size of 101 should be rejected with HTTP 422. "
        f"Received {response.status_code}: {response.text}"
    )


def test_nearby_stops_reject_out_of_range_latitude(
    client: TestClient,
) -> None:
    """Latitude outside the valid geographic range must be rejected."""
    path = _find_application_path("/transport/stops/nearby")

    response = client.get(
        path,
        params={
            "latitude": 91,
            "longitude": 0,
        },
    )

    assert response.status_code == 422, (
        "Latitude 91 should be rejected with HTTP 422. "
        f"Received {response.status_code}: {response.text}"
    )


def test_nearby_stops_reject_out_of_range_longitude(
    client: TestClient,
) -> None:
    """Longitude outside the valid geographic range must be rejected."""
    path = _find_application_path("/transport/stops/nearby")

    response = client.get(
        path,
        params={
            "latitude": 0,
            "longitude": 181,
        },
    )

    assert response.status_code == 422, (
        "Longitude 181 should be rejected with HTTP 422. "
        f"Received {response.status_code}: {response.text}"
    )


def test_nearby_stops_reject_nonpositive_radius(
    client: TestClient,
) -> None:
    """A zero search radius must be rejected."""
    path = _find_application_path("/transport/stops/nearby")

    response = client.get(
        path,
        params={
            "latitude": 10,
            "longitude": 37,
            "radius": 0,
        },
    )

    # Some APIs call this parameter "radius_meters". Discover it from
    # OpenAPI to avoid relying on an undocumented alias.
    if response.status_code == 422:
        return

    schema = _get_openapi_schema()
    registered_path = _normalise_path(path)
    parameters: list[dict[str, Any]] = []

    path_item = schema["paths"].get(registered_path, {})
    operation = path_item.get("get", {}) if isinstance(path_item, dict) else {}

    if isinstance(operation, dict):
        parameters = [
            parameter
            for parameter in operation.get("parameters", [])
            if isinstance(parameter, dict)
        ]

    radius_names = [
        parameter.get("name")
        for parameter in parameters
        if parameter.get("name") in {"radius", "radius_meters"}
    ]

    if not radius_names:
        pytest.skip(
            "The nearby-stops radius parameter could not be identified "
            "from the generated OpenAPI schema."
        )

    response = client.get(
        path,
        params={
            "latitude": 10,
            "longitude": 37,
            radius_names[0]: 0,
        },
    )

    assert response.status_code == 422, (
        "A zero nearby-stops radius should be rejected with HTTP 422. "
        f"Received {response.status_code}: {response.text}"
    )
