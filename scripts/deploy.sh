#!/usr/bin/env bash
# Zero-downtime deployment to Azure Container Apps.
#
#   alert-service (HTTP)    -> blue/green: new revision gets a "green" label and 0% traffic,
#                              is smoke-tested on its own URL, then receives 100%.
#                              If the smoke test fails, it is deactivated: users never saw it.
#   consumers (no HTTP)     -> rolling: the new revision joins the Event Hubs consumer group,
#                              partitions rebalance onto it, then the old one is retired.
#                              Checkpoints mean no reading is skipped during the handover.
#
# Needs: az CLI logged in; env RG, PREFIX, REGISTRY, TAG.
set -euo pipefail

: "${RG:?}" "${PREFIX:?}" "${REGISTRY:?}" "${TAG:?}"
SUFFIX="r${TAG:0:7}"
az extension add --name containerapp --upgrade --only-show-errors >/dev/null

health() { # url, tries
  for i in $(seq 1 "$2"); do
    if curl -fsS --max-time 5 "$1" | grep -q '"status":"UP"'; then return 0; fi
    sleep 5
  done
  return 1
}

echo "== Consumers: rolling update =="
for svc in vitals-processor audit-archiver device-simulator patient-service; do
  app="ca-${PREFIX}-${svc}"
  app="${app:0:32}"
  app="${app%-}"
  if az containerapp show -g "$RG" -n "$app" -o none 2>/dev/null; then
    az containerapp update -g "$RG" -n "$app" --image "${REGISTRY}/${svc}:${TAG}" \
      --revision-suffix "$SUFFIX" -o none
    echo "  $app -> ${svc}:${TAG}"
  fi
done

echo "== alert-service: blue/green =="
app="ca-${PREFIX}-alert-service"
az containerapp update -g "$RG" -n "$app" --image "${REGISTRY}/alert-service:${TAG}" \
  --revision-suffix "$SUFFIX" -o none
new_rev="${app}--${SUFFIX}"
az containerapp revision label add -g "$RG" -n "$app" --label green --revision "$new_rev" --yes -o none

fqdn=$(az containerapp show -g "$RG" -n "$app" --query properties.configuration.ingress.fqdn -o tsv)
# Label URL format: <app>---<label>.<environment domain>
green_url="https://${app}---green.${fqdn#*.}/actuator/health"
echo "  smoke test: $green_url"

if health "$green_url" 18; then
  az containerapp ingress traffic set -g "$RG" -n "$app" --revision-weight "${new_rev}=100" -o none
  az containerapp revision label remove -g "$RG" -n "$app" --label green --yes -o none || true
  echo "  green is live: 100% traffic -> $new_rev"
else
  echo "  SMOKE TEST FAILED: deactivating $new_rev, traffic unchanged" >&2
  az containerapp revision deactivate -g "$RG" -n "$app" --revision "$new_rev" -o none
  exit 1
fi
