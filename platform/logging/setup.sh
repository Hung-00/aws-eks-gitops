#!/bin/sh
# Prepares Elasticsearch and Kibana. Safe to run again: every call is an upsert.
set -eu
ES=http://elasticsearch:9200
KIBANA=http://kibana:5601

until curl -fsS "$KIBANA/api/status" >/dev/null 2>&1; do echo "waiting for Kibana"; sleep 5; done

# Logstash may have started the data stream before the template existed. Remember
# that, so the stream can be moved onto the template below.
new=$(curl -s -o /dev/null -w '%{http_code}' "$ES/_index_template/logs-orders")

# Replicas are 0 because there is one node; logs are dropped after three days.
curl -fsS -X PUT "$ES/_index_template/logs-orders" -H 'Content-Type: application/json' -d '{
  "index_patterns": ["logs-orders-*"],
  "priority": 500,
  "data_stream": {},
  "composed_of": ["logs@mappings", "logs@settings", "ecs@mappings"],
  "ignore_missing_component_templates": ["logs@mappings", "logs@settings", "ecs@mappings"],
  "template": {
    "settings": { "number_of_replicas": 0 },
    "lifecycle": { "data_retention": "3d" }
  }
}'

if [ "$new" = 404 ] && curl -fs -o /dev/null "$ES/_data_stream/logs-orders-demo"; then
  curl -fsS -X POST "$ES/logs-orders-demo/_rollover"
  curl -fsS -X PUT "$ES/_data_stream/logs-orders-demo/_lifecycle" \
    -H 'Content-Type: application/json' -d '{ "data_retention": "3d" }'
fi

curl -fsS -X POST "$KIBANA/api/data_views/data_view" -H 'kbn-xsrf: setup' -H 'Content-Type: application/json' -d '{
  "override": true,
  "data_view": { "id": "orders", "name": "Orders logs", "title": "logs-orders-*", "timeFieldName": "@timestamp" }
}'
echo; echo "logging is ready"
