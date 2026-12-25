"""orders-api: accepts orders, stores them in DynamoDB and queues them in SQS."""

import logging
import os
import time
import uuid

from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from pydantic import BaseModel, Field

import orders
from observability import APP_ENV, APP_VERSION, get_logger

ENABLE_CHAOS = os.getenv("ENABLE_CHAOS", "false").lower() == "true"
UNLOGGED_PATHS = {"/healthz", "/metrics"}

REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "HTTP request latency", ["method", "path"])

log = get_logger("orders-api")
app = FastAPI(title="orders-api", version=APP_VERSION)


class NewOrder(BaseModel):
    sku: str
    qty: int = Field(ge=1, le=1000)


@app.middleware("http")
async def observe(request: Request, call_next):
    request_id = request.headers.get("x-request-id") or uuid.uuid4().hex
    request.state.request_id = request_id
    start = time.perf_counter()
    try:
        response = await call_next(request)
    except Exception:
        log.exception("unhandled error", extra={"fields": {"request_id": request_id}})
        response = Response("internal error", status_code=500)
    elapsed = time.perf_counter() - start

    # The route template keeps metric cardinality bounded; raw URLs would not.
    route = request.scope.get("route")
    path = route.path if route else "unmatched"
    REQUESTS.labels(request.method, path, str(response.status_code)).inc()
    LATENCY.labels(request.method, path).observe(elapsed)

    if path not in UNLOGGED_PATHS:
        fields = {
            "request_id": request_id,
            "method": request.method,
            "path": path,
            "status": response.status_code,
            "duration_ms": round(elapsed * 1000, 2),
        }
        level = logging.ERROR if response.status_code >= 500 else logging.INFO
        log.log(level, "request", extra={"fields": fields})
    response.headers["x-request-id"] = request_id
    return response


@app.get("/healthz")
def health():
    # Deliberately does not call AWS: restarting pods would not fix an AWS outage.
    return {"status": "ok"}


@app.get("/version")
def version():
    return {"version": APP_VERSION, "env": APP_ENV}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.post("/api/orders", status_code=201)
def create_order(body: NewOrder, request: Request):
    try:
        return orders.create(body.sku, body.qty, request.state.request_id)
    except orders.UnknownSku:
        raise HTTPException(422, f"unknown sku: {body.sku}") from None


@app.get("/api/orders/{order_id}")
def get_order(order_id: str):
    order = orders.get(order_id)
    if order is None:
        raise HTTPException(404, "order not found")
    return order


@app.get("/api/chaos")
def chaos():
    """Fail on purpose, to exercise alerts and log search. Off outside dev."""
    if not ENABLE_CHAOS:
        raise HTTPException(404, "not found")
    raise RuntimeError("chaos endpoint called")
