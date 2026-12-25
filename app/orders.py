"""Orders in DynamoDB, events in SQS.

boto3 reads the region, credentials and endpoint from the environment. On EKS the
credentials come from Pod Identity; locally AWS_ENDPOINT_URL points at an emulator.
"""

import json
import os
import uuid
from decimal import Decimal
from functools import cache

import boto3
from botocore.exceptions import ClientError

TABLE_NAME = os.getenv("TABLE_NAME", "orders")
QUEUE_NAME = os.getenv("QUEUE_NAME", "orders")

PRICES = {"keyboard": Decimal("45.00"), "mouse": Decimal("20.00"), "monitor": Decimal("180.00")}
BULK_QTY = 10
BULK_DISCOUNT = Decimal("0.10")


class UnknownSku(Exception):
    pass


@cache
def table():
    return boto3.resource("dynamodb").Table(TABLE_NAME)


@cache
def queue():
    return boto3.resource("sqs").get_queue_by_name(QueueName=QUEUE_NAME)


def price(sku: str, qty: int) -> Decimal:
    if sku not in PRICES:
        raise UnknownSku(sku)
    discount = BULK_DISCOUNT if qty >= BULK_QTY else Decimal(0)
    return (PRICES[sku] * qty * (1 - discount)).quantize(Decimal("0.01"))


def create(sku: str, qty: int, request_id: str) -> dict:
    order = {
        "order_id": uuid.uuid4().hex,
        "sku": sku,
        "qty": qty,
        "total": price(sku, qty),
        "status": "pending",
    }
    table().put_item(Item=order)
    queue().send_message(
        MessageBody=json.dumps({"order_id": order["order_id"], "request_id": request_id})
    )
    return order


def get(order_id: str) -> dict | None:
    return table().get_item(Key={"order_id": order_id}).get("Item")


def confirm(order_id: str) -> bool:
    """Move a pending order to confirmed. False if it was already done.

    SQS delivers at least once, so the condition is what makes a repeat harmless.
    """
    try:
        table().update_item(
            Key={"order_id": order_id},
            UpdateExpression="SET #s = :confirmed",
            ConditionExpression="#s = :pending",
            ExpressionAttributeNames={"#s": "status"},
            ExpressionAttributeValues={":confirmed": "confirmed", ":pending": "pending"},
        )
    except ClientError as err:
        if err.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return False
        raise
    return True
