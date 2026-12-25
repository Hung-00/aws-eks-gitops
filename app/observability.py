"""Structured logs shared by the API and the worker."""

import json
import logging
import os
import sys
from datetime import UTC, datetime

from prometheus_client import Gauge

APP_VERSION = os.getenv("APP_VERSION", "dev")
APP_ENV = os.getenv("APP_ENV", "local")

Gauge("app_build_info", "Running version", ["version", "env"]).labels(APP_VERSION, APP_ENV).set(1)


class JsonFormatter(logging.Formatter):
    def __init__(self, service: str):
        super().__init__()
        self.service = service

    def format(self, record: logging.LogRecord) -> str:
        entry = {
            "@timestamp": datetime.fromtimestamp(record.created, UTC).isoformat(),
            "level": record.levelname.lower(),
            "message": record.getMessage(),
            "service": self.service,
            "env": APP_ENV,
            "version": APP_VERSION,
            **getattr(record, "fields", {}),
        }
        if record.exc_info:
            entry["error"] = self.formatException(record.exc_info)
        return json.dumps(entry)


def get_logger(service: str) -> logging.Logger:
    log = logging.getLogger(service)
    if not log.handlers:
        handler = logging.StreamHandler(sys.stdout)
        handler.setFormatter(JsonFormatter(service))
        log.addHandler(handler)
        log.setLevel(logging.INFO)
    return log
