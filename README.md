# InvoiceIQ: a secure BigQuery data agent on Gemini Agent Platform

Ask your invoice data questions in plain English. InvoiceIQ is an AI agent that turns natural-language questions into SQL, runs them on BigQuery, and explains the results. It runs on **Agent Runtime** with its own **Agent Identity**, so it has no access to your data until you explicitly grant it.

Deployment is one command. Granting permissions is a separate, deliberate manual step.

---

## Contents

1. [Key concepts](#key-concepts)
2. [Architecture](#architecture)
3. [Repository layout](#repository-layout)
4. [Prerequisites](#prerequisites)
5. [Quick start](#quick-start)
6. [Configuration](#configuration)
7. [What deploy.sh does](#what-deploysh-does)
8. [Grant permissions (manual step)](#grant-permissions-manual-step)
9. [Test the agent](#test-the-agent)
10. [Sample data](#sample-data)
11. [Troubleshooting](#troubleshooting)
12. [Cleanup](#cleanup)
13. [Security notes](#security-notes)

---

## Key concepts

| Term | Meaning |
|------|---------|
| **AI agent** | An LLM-driven program that plans, calls tools, observes results and repeats until the task is done. A chatbot answers; an agent acts. |
| **Gemini Agent Platform** | Google Cloud's managed platform for building, running and governing agents (formerly under the Vertex AI name). |
| **Agent Runtime** | The managed service that hosts and scales a deployed agent and provides a Playground to chat with it. |
| **ADK (Agent Development Kit)** | Open-source Python framework. An agent is defined by a model, instructions and tools. |
| **Model** | The Gemini model that reasons about the question and writes SQL (configured by `MODEL`). |
| **Tool** | A capability the agent can call. Here, `BigQueryToolset` lists schemas, runs queries and inserts rows. |
| **Agent Identity** | A unique `principal://...` identity assigned to the deployed agent instead of a shared service account. It starts with no permissions. |
| **ADC** | Application Default Credentials. Inside Agent Runtime they resolve to the agent's own principal. |

---

## Architecture

![InvoiceIQ Architecture](arch.png)

### Runtime: how a question becomes an answer

1. The user asks a question in the Playground.
2. The ADK agent sends the question and its instructions to Gemini.
3. Gemini decides which BigQuery tool to call and writes the SQL.
4. The agent calls BigQuery using its **default credentials**, which resolve to the agent's own principal.
5. **IAM checks that principal** on every call. Without the roles, the call returns Access Denied.
6. BigQuery returns rows, Gemini summarizes them, and the answer appears in the Playground.

### Components

| Component | Role |
|-----------|------|
| Playground | Chat UI in the console for testing the deployed agent |
| ADK agent | Holds the model, instructions and BigQuery tools |
| Gemini model | Reasoning and SQL generation |
| BigQuery | Stores the `pool_data.invoices` table |
| Agent Identity | The agent's own principal, used for all BigQuery access |
| IAM | Allows or denies each call based on the roles you granted |
| Staging bucket | Holds the packaged agent during deployment |
| Cloud Logging | Records prompts, responses and tool calls |

---

## Repository layout

```
invoiceiq-agent/
├── config.env              # the only file you edit
├── deploy.sh               # one-click provisioning and deployment
├── grant_iam.sh            # manual step: grant BigQuery roles to the agent
├── deploy.py               # deploys the agent (reads env, no edits needed)
├── arch.png                # architecture diagram
├── README.md
├── data/
│   └── past_invoices.csv   # 15 sample invoices
└── bigquery_agent/
    ├── agent.py            # ADK agent: model, instructions, BigQuery toolset
    ├── callback_logging.py # logs prompts, responses and tool calls
    ├── requirements.txt
    └── __init__.py
```

---

## Prerequisites

- A Google Cloud project with billing enabled
- Cloud Shell (recommended), or a machine with `gcloud`, `bq`, `python3` (3.10+) and `pip`
- Permission to enable APIs, create buckets and datasets, deploy to Agent Runtime, and edit project IAM (Owner or equivalent is simplest)
- Access to a Gemini model in your chosen region

---

## Quick start

```bash
# 1. Open Cloud Shell in your project, then upload and unzip the package
unzip invoiceiq-agent.zip && cd invoiceiq-agent

# 2. Edit the single config file
nano config.env

# 3. Deploy (about 10 minutes)
chmod +x *.sh
./deploy.sh

# 4. Manual step: grant the agent its BigQuery roles
./grant_iam.sh

# 5. Test in the Playground (see "Test the agent")
```

---

## Configuration

Edit only `config.env`:

| Variable | Default | Description |
|----------|---------|-------------|
| `PROJECT_ID` | empty | Your project. Empty means the active `gcloud` project. |
| `REGION` | `us-central1` | Region for the agent, bucket and dataset |
| `AGENT_NAME` | `BigQuery Invoice Agent` | Display name shown in Deployments |
| `MODEL` | `gemini-3.8-flash` | Gemini model ID available in your project |
| `MODEL_LOCATION` | `global` | Vertex AI model endpoint location |
| `BQ_DATASET` | `pool_data` | BigQuery dataset name |
| `BQ_TABLE` | `invoices` | BigQuery table name |
| `STAGING_BUCKET` | empty | Empty means `gs://<PROJECT_ID>-bucket`, created if missing. Set it to use your own bucket (same project, ideally same region). |

> The agent's instructions in `bigquery_agent/agent.py` reference the dataset `pool_data` and table `invoices`. If you change `BQ_DATASET` or `BQ_TABLE`, update the instructions to match.

---

## What deploy.sh does

| Step | Action |
|------|--------|
| 1 | Enables the Vertex AI, BigQuery, Cloud Logging and Cloud Storage APIs |
| 2 | Creates the staging bucket if it does not exist |
| 3 | Creates the dataset and loads `data/past_invoices.csv` into the invoices table |
| 4 | Installs Python dependencies and writes `bigquery_agent/.env` |
| 5 | Runs `deploy.py`, which deploys the agent with an Agent Identity and saves its resource name to `.deployed_agent` |

The script is safe to re-run. The table is reloaded with `--replace`, and an existing bucket is reused.

It deliberately **does not** grant IAM roles. The agent's principal only exists after deployment, and keeping the grant manual makes access an explicit decision.

---

## Grant permissions (manual step)

A freshly deployed agent is **denied by default**. Grant its own identity these two roles:

| Role | Why |
|------|-----|
| `roles/bigquery.user` | Run queries and jobs |
| `roles/bigquery.dataEditor` | Read tables and insert rows |

**Option A: script**

```bash
./grant_iam.sh                       # tries to detect the principal automatically
./grant_iam.sh "principal://..."     # or pass the principal explicitly
```

**Option B: console**

1. Go to **Agents > Deployments**, open your agent, and copy its principal from the **Identity** tab.
2. Go to **IAM & Admin > IAM > Grant access**.
3. Paste the `principal://...` string, add **BigQuery User** and **BigQuery Data Editor**, and save.

**Option C: gcloud**

```bash
PRINCIPAL="principal://agents.global.org-<ORG_ID>.system.id.goog/resources/aiplatform/projects/<PROJECT_NUMBER>/locations/<REGION>/reasoningEngines/<ENGINE_ID>"

for ROLE in roles/bigquery.dataEditor roles/bigquery.user; do
  gcloud projects add-iam-policy-binding <PROJECT_ID> \
    --member="$PRINCIPAL" --role="$ROLE" --condition=None
done
```

> Bind the roles to the agent's individual `principal://...` identity. Do not edit the existing `principalSet://...` entry. If your project has no organization, the trust domain in the principal may differ from `org-<ORG_ID>`, so copy the exact value from the console.

Wait 1 to 2 minutes for IAM to propagate, then start a **new** Playground chat.

---

## Test the agent

Open **Agents > Deployments > your agent > Playground**.

1. **Before the grant** (optional, to see Agent Identity at work): ask `What is the schema of the invoices table?` Expect an Access Denied error.
2. **After the grant**, ask:

| Prompt | Expected result |
|--------|-----------------|
| What is the schema of the invoices table? | Six columns: `invoice_date`, `date_processed`, `invoice_id`, `vendor_name`, `invoice_total`, `payment_status` |
| What was the total sum of the invoice totals that arrived in April 2026? | $7,672.85 |
| What invoices are not paid? | 6 invoices (INV-1004, 1006, 1008, 1010, 1012, 1014) |
| What is the total number of unpaid invoices we currently have? | 6 |
| Add invoice INV-2001 from Acme Supply for $500 dated 2026-06-10 | One row inserted, `payment_status` defaults to `UNPAID` |

---

## Sample data

`data/past_invoices.csv` holds 15 sample invoices (January to June 2026) across five vendors.

| Column | Type |
|--------|------|
| `invoice_date` | DATE |
| `date_processed` | DATE |
| `invoice_id` | STRING |
| `vendor_name` | STRING |
| `invoice_total` | FLOAT |
| `payment_status` | STRING (`PAID` or `UNPAID`) |

The data is illustrative. Replace the CSV with your own file (same columns) before running `deploy.sh` to use your real invoices.

---

## Troubleshooting

| Symptom | Likely cause and fix |
|---------|----------------------|
| `Access Denied` in the Playground | Roles not granted, or still propagating. Run `./grant_iam.sh`, wait 1 to 2 minutes, start a new chat. |
| `grant_iam.sh` cannot detect the principal | Copy it from the console Identity tab and pass it as an argument. |
| Roles granted but still denied | Check you bound the individual `principal://` identity, not the `principalSet://` entry. |
| Deploy fails on the bucket | Check the bucket name, that it is in the same project, and your storage permissions. |
| Model not found or not allowed | Set `MODEL` in `config.env` to a Gemini model available in your project and region. |
| `IdentityType.AGENT_IDENTITY` not found | Upgrade the SDK (`pip install -U google-cloud-aiplatform[agent_engines]`) or list options: `python3 -c "from vertexai._genai import types; print(list(types.IdentityType))"` |
| `SyntaxError` when running `deploy.py` | Run `./deploy.sh` instead of editing or calling `deploy.py` by hand. |
| BigQuery location mismatch | Keep dataset, queries and `REGION` consistent. |

View agent logs in **Cloud Logging** (prompts, responses and tool calls are logged by `callback_logging.py`).

---

## Cleanup

```bash
# Delete the agent: Console > Agents > Deployments > your agent > Delete

# Remove the BigQuery dataset
bq rm -r -f -d <PROJECT_ID>:pool_data

# Remove the staging bucket
gcloud storage rm -r gs://<PROJECT_ID>-bucket

# Remove IAM bindings for the agent principal (repeat for both roles)
gcloud projects remove-iam-policy-binding <PROJECT_ID> \
  --member="<PRINCIPAL>" --role="roles/bigquery.user"
```

Costs come from Agent Runtime, Gemini model usage, BigQuery queries and storage. Delete the resources above when you are done experimenting.

---

## Security notes

- **Least privilege:** the agent receives only BigQuery User and BigQuery Data Editor, at project level. For tighter control, grant Data Editor on the dataset instead of the project.
- **No shared service account:** the agent authenticates as its own principal, so its access can be audited and revoked on its own.
- **Write access is enabled:** the toolset runs with `WriteMode.ALLOWED` so the agent can insert invoices. Switch it to read-only in `agent.py` if you only need analytics.
- **Logging:** prompts and responses are written to Cloud Logging. Avoid putting sensitive data in prompts if that does not suit your policy.
- **Manual grant by design:** reviewing the principal and approving the roles yourself is the point of Agent Identity.

# cymbol-invoiceIQ-agent-gemini-enterprise
