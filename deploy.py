"""Deploy bigquery_agent to Agent Runtime with an Agent Identity.
All values come from environment variables set by deploy.sh (from config.env)."""
import os, sys
import vertexai
from vertexai._genai import types

def need(name):
    v = os.environ.get(name)
    if not v:
        sys.exit(f"Missing env var {name}. Run ./deploy.sh instead of calling deploy.py directly.")
    return v

project, region = need("PROJECT_ID"), need("REGION")
display_name, bucket, model = need("AGENT_NAME"), need("STAGING_BUCKET"), need("MODEL")
os.environ["GOOGLE_CLOUD_PROJECT"] = project   # agent.py reads these at import time
os.environ["MODEL"] = model

from bigquery_agent.agent import root_agent as local_agent

with open("bigquery_agent/requirements.txt") as f:
    requirements = [l.strip() for l in f if l.strip() and not l.startswith("#")]

vertexai.init(project=project, location=region)
client = vertexai.Client(project=project, location=region)

config = {
    "display_name": display_name,
    "identity_type": types.IdentityType.AGENT_IDENTITY,  # own identity, no shared SA
    "staging_bucket": bucket,
    "python_version": "3.12",
    "requirements": requirements,
    "extra_packages": ["./bigquery_agent"],
    "env_vars": {
        "GOOGLE_GENAI_USE_VERTEXAI": "TRUE",
        "GOOGLE_CLOUD_LOCATION": os.environ.get("MODEL_LOCATION", "global"),
        "MODEL": model,
    },
}

print(f"Deploying '{display_name}' to Agent Runtime ({region}) with Agent Identity... (5-10 min)")
remote = client.agent_engines.create(agent=local_agent, config=config)
name = remote.api_resource.name
open(".deployed_agent", "w").write(name + "\n")
print("\nAgent deployed successfully!")
print(f"Resource Name: {name}")
