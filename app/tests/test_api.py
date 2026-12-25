import json
import sys

import pytest
from fastapi.testclient import TestClient

import main
import orders

client = TestClient(main.app)


@pytest.mark.parametrize(("qty", "total"), [(1, 45), (9, 405), (10, 405), (11, 445.5)])
def test_bulk_discount_starts_at_ten(qty, total):
    assert client.post("/api/orders", json={"sku": "keyboard", "qty": qty}).json()["total"] == total


def test_order_is_stored_and_queued():
    created = client.post(
        "/api/orders", json={"sku": "mouse", "qty": 2}, headers={"x-request-id": "abc"}
    )
    assert created.status_code == 201
    order = created.json()
    assert client.get(f"/api/orders/{order['order_id']}").json() == order
    (message,) = orders.queue().receive_messages()
    assert json.loads(message.body) == {"order_id": order["order_id"], "request_id": "abc"}


@pytest.mark.parametrize("body", [{"sku": "nope", "qty": 1}, {"sku": "mouse", "qty": 0}])
def test_bad_order_is_rejected(body):
    assert client.post("/api/orders", json=body).status_code == 422


def test_missing_order_is_404():
    assert client.get("/api/orders/nope").status_code == 404


def test_metrics_use_route_template_not_raw_url():
    client.get("/some/random/url")
    text = client.get("/metrics").text
    assert 'path="unmatched"' in text
    assert "/some/random/url" not in text


def test_request_is_logged_as_json(capsys, monkeypatch):
    monkeypatch.setattr(main.log.handlers[0], "stream", sys.stdout)
    client.get("/version", headers={"x-request-id": "abc"})
    entry = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
    assert (entry["request_id"], entry["path"], entry["status"]) == ("abc", "/version", 200)


def test_chaos_is_off_by_default_and_returns_500_when_on(monkeypatch):
    assert client.get("/api/chaos").status_code == 404
    monkeypatch.setattr(main, "ENABLE_CHAOS", True)
    assert client.get("/api/chaos").status_code == 500
