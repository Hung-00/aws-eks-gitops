# Runbook

One entry per alert in `platform/monitoring/alerts.yml`. To practise, run
`scripts/verify.sh`: it triggers `OrdersHighErrorRate` on purpose.

## OrdersHighErrorRate

More than 5% of API requests fail for a minute.

1. Check whether a deploy caused it: `git log --oneline -5 -- deploy/overlays` and the
   "Running version" panel in Grafana.
2. Find the error. In Kibana, open *Discover*, pick "Orders logs", and search
   `level : "error"`. `error.stack_trace` holds the traceback; `request_id` links
   the API line to the worker line.
3. If a deploy caused it, roll back with `git revert <commit>` and push. Argo CD rolls
   out the previous image. Do not use `kubectl rollout undo`: Argo CD reverts it.
4. If DynamoDB or SQS is failing, the traceback shows a `botocore` error. Locally,
   check `kubectl -n aws-local logs deploy/moto -c moto`. On AWS, check throttling
   and the AWS Health Dashboard.

## OrdersHighLatency

95th-percentile latency is above 500 ms for five minutes.

1. Compare with the request rate in Grafana. If both rose, add replicas in the overlay
   (on EKS the autoscaler should already have done it; see `kubectl get hpa -A`).
2. If only latency rose, a dependency is slow. Every order makes one DynamoDB call and
   one SQS call, so check those first.

## OrdersTargetDown

Prometheus cannot reach a pod for a minute.

1. `kubectl -n <namespace> get pods`, then `describe` and `logs --previous`.
2. `OOMKilled`: raise the memory limit in `deploy/base`. `ImagePullBackOff`: the tag in
   the overlay is not in the registry.

## OrdersWorkerErrors

The worker failed to process a message. SQS redelivers it, and after three attempts
moves it to the dead-letter queue. On AWS a CloudWatch alarm watches that queue.

1. In Kibana, search `service.name : "orders-worker" and level : "error"`.
2. Fix the cause and deploy it. Then move the messages back with *Start DLQ redrive* in
   the SQS console. Processing a message twice is safe: the worker only confirms an
   order that is still pending.
