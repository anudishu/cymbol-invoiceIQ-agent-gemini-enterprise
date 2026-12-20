#!/usr/bin/env bash
# Manual step: give the agent's OWN identity BigQuery access.
# Usage:  ./grant_iam.sh                 # auto-detects principal from .deployed_agent
#         ./grant_iam.sh "principal://..."   # or paste it from the console Identity tab
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env
PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
PRINCIPAL="${1:-}"

if [[ -z "$PRINCIPAL" ]]; then
  RES="$(cat .deployed_agent 2>/dev/null || true)"
  [[ -z "$RES" ]] && { echo "No .deployed_agent file. Pass the principal as an argument."; exit 1; }
  TOKEN="$(gcloud auth print-access-token)"
  ID="$(curl -s -H "Authorization: Bearer $TOKEN" \
    "https://${REGION}-aiplatform.googleapis.com/v1beta1/${RES}" \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("spec",{}).get("effectiveIdentity",""))')"
  [[ -z "$ID" ]] && { echo "Could not auto-detect identity. Copy it from Console > Agents > Deployments > your agent > Identity and pass it as an argument."; exit 1; }
  [[ "$ID" == principal://* ]] && PRINCIPAL="$ID" || PRINCIPAL="principal://$ID"
fi

echo "Granting roles to: $PRINCIPAL"
for ROLE in roles/bigquery.dataEditor roles/bigquery.user; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="$PRINCIPAL" --role="$ROLE" --condition=None >/dev/null
  echo "  granted $ROLE"
done
echo "Done. Wait 1-2 min, then open the Playground in a NEW chat."
