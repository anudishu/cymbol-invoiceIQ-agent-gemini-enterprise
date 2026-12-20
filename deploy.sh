#!/usr/bin/env bash
# One-click: APIs -> bucket -> BigQuery data -> deps -> .env -> deploy agent.
# IAM is intentionally NOT done here. After this finishes, run ./grant_iam.sh
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
[[ -z "$PROJECT_ID" || "$PROJECT_ID" == "(unset)" ]] && { echo "Set PROJECT_ID in config.env or run: gcloud config set project <id>"; exit 1; }
STAGING_BUCKET="${STAGING_BUCKET:-gs://${PROJECT_ID}-bucket}"
export PROJECT_ID REGION AGENT_NAME MODEL MODEL_LOCATION STAGING_BUCKET BQ_DATASET BQ_TABLE
export PATH="$PATH:$HOME/.local/bin"

echo "== Project: $PROJECT_ID | Region: $REGION | Model: $MODEL | Bucket: $STAGING_BUCKET"

echo "[1/5] Enabling APIs"
gcloud services enable aiplatform.googleapis.com bigquery.googleapis.com \
  logging.googleapis.com storage.googleapis.com --project "$PROJECT_ID"

echo "[2/5] Staging bucket"
gcloud storage buckets describe "$STAGING_BUCKET" --project "$PROJECT_ID" >/dev/null 2>&1 \
  || gcloud storage buckets create "$STAGING_BUCKET" --project "$PROJECT_ID" --location "$REGION"

echo "[3/5] BigQuery dataset + table"
bq --project_id="$PROJECT_ID" --location="$REGION" mk --force --dataset \
  --description "Cymbal Pools vendor invoices" "$PROJECT_ID:$BQ_DATASET"
bq --project_id="$PROJECT_ID" --location="$REGION" load --replace --source_format=CSV \
  --skip_leading_rows=1 "$PROJECT_ID:$BQ_DATASET.$BQ_TABLE" ./data/past_invoices.csv \
  invoice_date:DATE,date_processed:DATE,invoice_id:STRING,vendor_name:STRING,invoice_total:FLOAT,payment_status:STRING

echo "[4/5] Python deps + .env"
python3 -m pip install -q -r bigquery_agent/requirements.txt
cat > bigquery_agent/.env <<ENV
GOOGLE_GENAI_USE_VERTEXAI=TRUE
GOOGLE_CLOUD_PROJECT=$PROJECT_ID
GOOGLE_CLOUD_LOCATION=$MODEL_LOCATION
MODEL=$MODEL
ENV

echo "[5/5] Deploying agent"
python3 deploy.py

echo
echo "== DONE. Manual step next:  ./grant_iam.sh   (then test in the Playground)"
