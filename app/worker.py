"""orders-worker: takes orders from SQS and confirms them in DynamoDB."""

import json
import signal
import threading

from prometheus_client import Counter, start_http_server

import orders
from observability import get_logger

PROCESSED = Counter("orders_processed_total", "Queue messages handled", ["result"])
log = get_logger("orders-worker")


def handle(message) -> None:
    """Confirm one order. A failed message is not deleted, so SQS retries it and
    moves it to the dead-letter queue after the queue's maxReceiveCount."""
    try:
        event = json.loads(message.body)
        result = "confirmed" if orders.confirm(event["order_id"]) else "duplicate"
    except Exception:
        PROCESSED.labels("error").inc()
        log.exception("order failed", extra={"fields": {"message_id": message.message_id}})
        return
    message.delete()
    PROCESSED.labels(result).inc()
    log.info(
        "order processed",
        extra={
            "fields": {
                "order_id": event["order_id"],
                "request_id": event.get("request_id"),
                "result": result,
            }
        },
    )


def run(stop: threading.Event) -> None:
    while not stop.is_set():
        try:
            messages = orders.queue().receive_messages(MaxNumberOfMessages=10, WaitTimeSeconds=10)
        except Exception:
            log.exception("receive failed, retrying")
            stop.wait(5)
            continue
        for message in messages:
            handle(message)


if __name__ == "__main__":
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    start_http_server(8080)
    log.info("worker started")
    run(stop)
    log.info("worker stopped")
