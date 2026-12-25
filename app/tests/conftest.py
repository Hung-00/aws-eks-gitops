import boto3
import pytest
from moto import mock_aws

import orders


@pytest.fixture(autouse=True)
def aws(monkeypatch):
    """Each test gets an empty in-memory DynamoDB table and SQS queue."""
    for name in ("AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"):
        monkeypatch.setenv(name, "test")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "ap-southeast-1")
    orders.table.cache_clear()
    orders.queue.cache_clear()
    with mock_aws():
        boto3.client("dynamodb").create_table(
            TableName=orders.TABLE_NAME,
            KeySchema=[{"AttributeName": "order_id", "KeyType": "HASH"}],
            AttributeDefinitions=[{"AttributeName": "order_id", "AttributeType": "S"}],
            BillingMode="PAY_PER_REQUEST",
        )
        boto3.client("sqs").create_queue(QueueName=orders.QUEUE_NAME)
        yield
