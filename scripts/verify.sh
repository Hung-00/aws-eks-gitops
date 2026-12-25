#!/usr/bin/env bash
# Checks each tool by its effect, not by whether its pod is running.
# shellcheck disable=SC2329 # the helpers are called through check()
source "$(dirname "$0")/lib.sh"
need kubectl curl python3
failed=0
check() { # check <description> <command...>, retried for up to two minutes
  local what=$1
  shift
  if retry 24 "$@" >/dev/null 2>&1; then echo "ok    $what"; else echo "FAIL  $what"; failed=1; fi
}

trap 'kill $(jobs -p) 2>/dev/null' EXIT
forward() { kubectl -n "$1" port-forward "svc/$2" "$3" >/dev/null 2>&1 & }
forward orders-dev orders-api 18080:80
forward monitoring prometheus 19090:9090
forward monitoring alertmanager 19093:9093
forward monitoring grafana 13000:3000
forward logging elasticsearch 19200:9200
forward logging kibana 15601:5601
API=http://localhost:18080
retry 12 curl -fs -o /dev/null "$API/healthz" || die "orders-api is not reachable"

# json <url> <python expression on d>: succeeds when the expression is true
json() { curl -fsS "${@:3}" "$1" | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not ($2))"; }
promql() { json "http://localhost:19090/api/v1/query" "$2" -G --data-urlencode "query=$1"; }

log "Kubernetes and the app"
REQUEST_ID=verify-$RANDOM$RANDOM
ORDER=$(curl -fsS "$API/api/orders" -H "x-request-id: $REQUEST_ID" -H 'Content-Type: application/json' \
  -d '{"sku":"monitor","qty":2}' | sed 's/.*"order_id":"\([^"]*\)".*/\1/')
check "order goes API -> DynamoDB -> SQS -> worker" json "$API/api/orders/$ORDER" 'd["status"]=="confirmed"'

log "Argo CD"
check "every application is synced and healthy" env ATTEMPTS=1 scripts/wait.sh
kubectl -n orders-prod scale deploy/orders-api --replicas=1 >/dev/null
two_replicas() { [[ $(kubectl -n orders-prod get deploy orders-api -o jsonpath='{.spec.replicas}') == 2 ]]; }
check "a manual change to prod is reverted" two_replicas

log "Prometheus, Alertmanager and Grafana"
check "Prometheus scrapes API and worker in dev and prod" \
  promql 'count(up{app=~"orders-.*"} == 1)' 'float(d["data"]["result"][0]["value"][1])>=5'
echo "      sending failing requests for two minutes..."
(for _ in $(seq 240); do curl -s -o /dev/null "$API/api/chaos"; sleep 0.5; done) &
check "failing requests make the alert reach Alertmanager" \
  json http://localhost:19093/api/v2/alerts 'any(a["labels"]["alertname"]=="OrdersHighErrorRate" for a in d)'
check "Grafana serves the dashboard from git" \
  json http://localhost:13000/api/dashboards/uid/orders 'd["meta"]["provisioned"]' -u "admin:$PASSWORD"
check "Grafana can query Prometheus" \
  json http://localhost:13000/api/datasources/uid/prometheus/health 'd["status"]=="OK"' -u "admin:$PASSWORD"

log "Elasticsearch, Logstash, Kibana"
check "one request id finds the API and the worker log lines" \
  json "http://localhost:19200/logs-orders-*/_search?q=request_id:%22$REQUEST_ID%22" \
  '{h["_source"]["service"]["name"] for h in d["hits"]["hits"]}=={"orders-api","orders-worker"}'
check "Kibana has the data view" \
  json http://localhost:15601/api/data_views/data_view/orders 'd["data_view"]["title"]=="logs-orders-*"'

[[ $failed == 0 ]] && log "All checks passed"
exit $failed
