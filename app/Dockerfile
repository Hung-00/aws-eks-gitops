FROM python:3.13-slim AS base
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /app

# CI runs the checks with `docker build --target test`, so Jenkins, GitLab and a
# laptop all use the same toolchain and need nothing but Docker.
FROM base AS test
COPY requirements*.txt ./
RUN pip install -r requirements-dev.txt
COPY . .
RUN ruff check . && ruff format --check . && pytest -q -p no:cacheprovider

FROM base AS runtime
COPY requirements.txt ./
RUN pip install -r requirements.txt && pip uninstall -y pip
COPY *.py ./
ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION}
USER 10001
EXPOSE 8080
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
