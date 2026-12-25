"""Create the tables and queues that infra/app.tf creates on AWS.

Moto keeps everything in memory, so this runs beside it and puts the resources
back whenever the emulator restarts.
"""

import json
import os
import time

import boto3
from botocore.exceptions import BotoCoreError, ClientError

dynamodb = boto3.client("dynamodb")
sqs = boto3.client("sqs")


def ensure(name: str) -> None:
    try:
        dynamodb.create_table(
            TableName=name,
            KeySchema=[{"AttributeName": "order_id", "KeyType": "HASH"}],
            AttributeDefinitions=[{"AttributeName": "order_id", "AttributeType": "S"}],
            BillingMode="PAY_PER_REQUEST",
        )
        print(f"created table {name}", flush=True)
    except dynamodb.exceptions.ResourceInUseException:
        pass
    dlq = sqs.create_queue(QueueName=f"{name}-dlq")["QueueUrl"]
    arn = sqs.get_queue_attributes(QueueUrl=dlq, AttributeNames=["QueueArn"])["Attributes"]
    redrive = {"deadLetterTargetArn": arn["QueueArn"], "maxReceiveCount": 3}
    sqs.create_queue(QueueName=name, Attributes={"RedrivePolicy": json.dumps(redrive)})


while True:
    try:
        for environment in os.environ["ENVIRONMENTS"].split(","):
            ensure(f"orders-{environment}")
    except (BotoCoreError, ClientError) as err:
        print(f"emulator not ready: {err}", flush=True)
    time.sleep(5)
