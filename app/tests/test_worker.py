from unittest.mock import Mock

import orders
import worker


def test_worker_confirms_order_and_removes_message():
    order = orders.create("mouse", 1, "req-1")
    (message,) = orders.queue().receive_messages(VisibilityTimeout=0)
    worker.handle(message)
    assert orders.get(order["order_id"])["status"] == "confirmed"
    assert orders.queue().receive_messages() == []


def test_repeated_message_is_harmless():
    order = orders.create("mouse", 1, "req-1")
    assert orders.confirm(order["order_id"]) is True
    assert orders.confirm(order["order_id"]) is False


def test_failed_message_is_left_for_retry():
    message = Mock(body="not json")
    worker.handle(message)
    message.delete.assert_not_called()
