# Phase 5: deploy the full design to Azure for Students

```text
                    ┌────────────── rg-pulse-prod-ci (Central India) ──────────────┐
gateways/simulator ─┼▶ Event Hubs ─▶ Container Apps (VNet) ─▶ private endpoints ─▶ Cosmos DB (+South India replica)
                    │   (IP allow-list)  processor · alerts ·                       Managed Redis · Storage (WORM, CMK)
                    │                    archiver · simulator                       Key Vault · Service Bus*
                    │   App Insights · Log Analytics · alert rules · budget · policy                      │
                    └───────────────────────────────────────────────────────────────┘
                    rg-pulse-prod-si (South India): same modules, warm standby, Event Hubs Geo-DR alias
   * Service Bus private endpoint only with Premium (off by default: cost)
```

Plan the money first: **apply for the demo window, collect evidence, destroy.** Rebuilding takes one
command. Read "Cost" at the end before your first apply.

## 0. Prerequisites (from LOCAL-DEV.md step 0, plus)

```bash
sudo pacman -S --needed azure-cli opentofu docker
az login
az account show -o table
curl -s ifconfig.me ; echo      # your public IP -> allowed_ip_ranges
```

Register resource providers once:

```bash
for p in Microsoft.App Microsoft.EventHub Microsoft.ServiceBus Microsoft.DocumentDB Microsoft.Cache \
         Microsoft.ContainerRegistry Microsoft.OperationalInsights Microsoft.Insights Microsoft.KeyVault \
         Microsoft.Storage Microsoft.Network Microsoft.ManagedIdentity Microsoft.Consumption \
         Microsoft.PolicyInsights; do az provider register --namespace $p; done
```

Check allowed regions (student subscriptions often restrict them):

```bash
az group create -n rg-region-test -l centralindia && az group delete -n rg-region-test -y
```

If it fails, the error lists the allowed regions: use those in the tfvars files.

## 1. Bootstrap the state storage (once)

```bash
cd infra/bootstrap
tofu init
tofu apply -var="location=centralindia"
tofu output
```

## 2. Configure the primary stack

```bash
cd ../live
cp backend/primary.hcl.example backend/primary.hcl     # fill storage_account_name from step 1
$EDITOR env/primary.tfvars                             # every line marked CHANGE
export TF_VAR_state_passphrase="$(openssl rand -base64 24)"
echo "$TF_VAR_state_passphrase"                         # SAVE IT in a password manager: lose it = lose the state
```

Share the passphrase with teammates privately (not in the repo, not in chat).

## 3. Create the registry first, then push images

The apps need images to exist before they can start, so build in three steps:

```bash
tofu init -backend-config=backend/primary.hcl
tofu apply -var-file=env/primary.tfvars \
  -target=azurerm_resource_group.this -target=module.registry -target=random_string.suffix

ACR=$(tofu output -raw acr_name)
TAG=$(git rev-parse --short=12 HEAD)
az acr login --name "$ACR"
cd ../..
for s in vitals-processor alert-service audit-archiver device-simulator patient-service; do
  docker build --build-arg SERVICE=$s -t "$ACR.azurecr.io/$s:$TAG" .
  docker push "$ACR.azurecr.io/$s:$TAG"
done
cd infra/live
```

## 4. Apply everything (20–40 minutes)

```bash
tofu plan  -var-file=env/primary.tfvars -var image_tag="$TAG" -out primary.tfplan
tofu apply primary.tfplan
tofu output
```

| Error | Fix |
| --- | --- |
| `RequestDisallowedByPolicy` / location not allowed | Use an allowed region in tfvars |
| Redis SKU not available in region | `redis_sku` = another Balanced size, or another region |
| Cosmos free tier already used in this subscription | `cosmos_free_tier = false` |
| Key Vault `ForbiddenByFirewall` creating the key | Your current IP isn't in `allowed_ip_ranges` |
| HIPAA initiative assignment fails | `enable_hipaa_initiative = false`, and assign "HITRUST/HIPAA" by hand in Defender for Cloud → Regulatory compliance |
| Container App revision unhealthy | `az containerapp logs show -g <rg> -n <app> --follow`: usually a role assignment still propagating; wait 5 minutes |

## 5. Check it works

```bash
DASH=$(tofu output -raw dashboard_url); API=$(tofu output -raw processor_api_url)
curl -s "$API/actuator/health" | jq          # status UP, redis UP
xdg-open "$DASH"                               # alerts appear live from the in-Azure simulator
```

- **Latency**: Portal → Application Insights → Logs → paste `docs/kql/alert-latency.kql`.
- **Archive files**: `az storage blob list --account-name $(tofu output -raw storage_account) -c telemetry-raw --auth-mode login -o table`
- **Immutability**: Portal → storage account → Containers → `audit` → Access policy (time-based retention).
- **Cosmos data**: `curl -s "$API/api/patients/<ref>/vitals" | jq` (the account is private, so the app's API is the evidence).

## 6. Dashboard sign-in with Entra ID (optional, recommended)

You need permission to create app registrations in your tenant. University tenants sometimes
block this; if so, skip it and record it as a limitation in the report.

```bash
FQDN=${DASH#https://}
APP_ID=$(az ad app create --display-name pulse-dashboard \
  --web-redirect-uris "https://$FQDN/.auth/login/aad/callback" \
  --enable-id-token-issuance true --query appId -o tsv)
export TF_VAR_auth_client_secret=$(az ad app credential reset --id "$APP_ID" --display-name easyauth --query password -o tsv)
# set auth_client_id = "<APP_ID>" in env/primary.tfvars, then:
tofu apply -var-file=env/primary.tfvars -var image_tag="$TAG"
```

Nurses now sign in, and acknowledgements record their name (the `X-MS-CLIENT-PRINCIPAL-NAME` header).

## 7. Connect GitHub (OIDC) for automatic deploys

```bash
tofu output github_vars     # set each as a GitHub repository variable (docs/CI-CD.md)
```

From now on a push to `main` runs the full pipeline and `scripts/deploy.sh` rolls out the new images
(blue/green for alert-service).

## 8. Secondary (DR) region

```bash
cp backend/secondary.hcl.example backend/secondary.hcl
# in env/secondary.tfvars set shared_cosmos_account_id / shared_cosmos_endpoint from `tofu output` (primary)
tofu init -reconfigure -backend-config=backend/secondary.hcl
tofu apply -var-file=env/secondary.tfvars -var image_tag="$TAG"
SECONDARY_EH=$(tofu output -raw eventhubs_namespace_id)
```

The secondary Event Hubs namespace is deliberately **empty**: Geo-DR pairing requires that, and copies the
`telemetry` hub and consumer groups from the primary. Until a failover, the secondary is passive, so its
consumers log connection retries. That's the expected warm-standby state.

Create the alias from the primary:

```bash
tofu init -reconfigure -backend-config=backend/primary.hcl
tofu apply -var-file=env/primary.tfvars -var image_tag="$TAG" -var dr_partner_eventhub_namespace_id="$SECONDARY_EH"
tofu output eventhubs_alias_fqdn      # gateways send here; failover re-points it
```

## Cost: what bills while it's up

Prices change, so price your exact configuration in the **Azure Pricing Calculator** before applying, and
quote the date in the report. What drives cost in this design, roughly from biggest to smallest:

| Item | Billed by | How we limit it |
| --- | --- | --- |
| Container Apps (processor min 2, others 1) | vCPU-seconds and GiB-seconds while running | destroy after the demo; `processor_min_replicas = 1` for dev |
| Azure Managed Redis | per hour, per node | `redis_high_availability = false` halves it; create only for demo week |
| Private endpoints (5) + private DNS zones | per endpoint-hour + per zone | the full design needs them; destroy after evidence |
| Event Hubs Standard (1 TU), Service Bus Standard | per hour / per operation | auto-inflate capped at 4 TU |
| Cosmos DB 400 RU/s shared, 2 regions | RU/s-hours per region | free tier covers 1,000 RU/s in one region; drop the 2nd region to save |
| Log Analytics | GB ingested | `daily_quota_gb = 1` hard cap |
| Storage (GRS) | GB-month + operations | lifecycle → Archive; demo data is tiny |
| Service Bus **Premium** | per messaging-unit-hour | OFF. More than the whole credit per month: switch on only for a short screenshot, then off |

The budget (`budget_amount`) emails all of you at 50%, 80% and 100% of actual spend and at 90% forecast.

## Tear down

```bash
./scripts/teardown.sh          # destroys secondary then primary, then proves nothing is left
```

Screenshot the output for the FinOps section. Key Vaults stay soft-deleted (free) for 7 days.
Never set `lock_immutability = true` on this subscription: a locked 7-year policy makes the
storage account undeletable until 2033.
