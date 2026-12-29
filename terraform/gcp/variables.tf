variable "deletion_protection" {
  type        = bool
  default     = false # lab: allow teardown. A prod tfvars would set true.
  description = "Destroy guard for managed resources (Cloud Run, Cloud SQL)."
}

variable "project_id" {
  description = "GCP project ID to deploy the POC into."
  type        = string
}

variable "region" {
  description = "GCP region for compute — Cloud Run, Cloud SQL, Cloud Tasks (us-west1, west coast)."
  type        = string
  default     = "us-west1"
}

variable "ar_region" {
  description = "Region of the Artifact Registry repo. Decoupled from var.region so compute can live in us-west1 while the images stay in us-central1 — Cloud Run pulls cross-region (no re-mirror needed)."
  type        = string
  default     = "us-central1"
}

variable "domain_name" {
  description = "Apex domain (managed at Namecheap)."
  type        = string
  default     = "careercaddy.online"
}

variable "image_tag" {
  description = "Image tag deployed across all services (a git SHA, or 'latest')."
  type        = string
  default     = "latest"
}

variable "db_tier" {
  description = "Cloud SQL machine tier."
  type        = string
  # db-f1-micro (0.6Gi, ~$8/mo) not db-g1-small (1.7Gi, ~$26/mo). The micro
  # tier's DEFAULT shared-core connection ceiling (~25) was exhausted by Cloud
  # Run's autoscaled fan-out once (2026-08-03, CC #228), which forced the
  # g1-small upsize — but both mitigations now hold on any tier:
  # CONN_MAX_AGE=0 (locals.tf) and an explicit max_connections=100 (sql.tf).
  # Downsized back 2026-09 (cost-down): api is min_scale=0 and traffic is near
  # zero, so the fan-out that caused CC-228 cannot recur at this scale. If
  # "remaining connection slots" 500s return, revert this one line.
  default = "db-f1-micro"
}

variable "postgres_version" {
  description = "Cloud SQL Postgres version enum."
  type        = string
  default     = "POSTGRES_16" # Cloud SQL max; the compose db is 18, closest managed is 16
}

variable "openai_api_key" {
  description = "Optional OpenAI key for the chat service."
  type        = string
  default     = ""
  sensitive   = true
}

variable "anthropic_api_key" {
  description = "Optional Anthropic key for the chat service."
  type        = string
  default     = ""
  sensitive   = true
}

# Outbound email (SMTP). When email_host_password is set, the api service
# switches from the console backend to real SMTP so signup/welcome + admin-notify
# mail actually sends. host/port/user are plain env; the password lands in Secret
# Manager (see secrets.tf). Defaults target Purelymail.
variable "email_host" {
  description = "SMTP host for outbound mail (e.g. Purelymail: smtp.purelymail.com)."
  type        = string
  default     = "smtp.purelymail.com"
}

variable "email_port" {
  description = "SMTP port (587 = STARTTLS/TLS, 465 = implicit SSL)."
  type        = number
  default     = 587
}

variable "email_host_user" {
  description = "SMTP auth user — the sending mailbox (e.g. noreply@yourdomain)."
  type        = string
  default     = ""
}

variable "email_host_password" {
  description = "SMTP mailbox/app password. Empty = console backend (no real send)."
  type        = string
  default     = ""
  sensitive   = true
}

# Observability (CC-231). The api, events and tasks services all run
# job_hunting/logfire_setup.py at startup, which returns before configuring
# anything when LOGFIRE_TOKEN is unset — so with this empty, prod ships NO
# request or exception spans anywhere, and the only trace of an incident is
# Cloud Logging. Empty is the self-hoster default; the hosted instance sets it
# in the gitignored terraform.tfvars.
variable "logfire_token" {
  description = "Pydantic Logfire write token for the Django services (api, events, tasks). Empty = logfire instrumentation is a silent no-op. Set in the gitignored terraform.tfvars, never here."
  type        = string
  default     = ""
  sensitive   = true
}

# Request-log export (see logging.tf). Off by default — the consumer lives outside
# this config, so a default apply should not create an undrained Pub/Sub topic.
variable "enable_log_export" {
  description = "Route Cloud Run request logs to a BigQuery dataset (see logging.tf) for SQL/BI. Off by default."
  type        = bool
  default     = false
}

variable "log_export_service" {
  description = "Which Cloud Run service's request log to export. Default `frontend` — the apex maps to it, so its log sees every request (api/events/mcp are same-origin internal hops)."
  type        = string
  default     = "frontend"
}

# Analytics — Metabase (BI) as a Cloud Run service (see analytics.tf). Gated by
# Metabase's own login; TLS via a Cloud Run domain mapping (no LB/caddy/VM). Off
# by default. Enabling it needs enable_log_export = true (Metabase reads the
# BigQuery request-log dataset).
variable "enable_analytics_host" {
  description = "Provision the Metabase (BI) Cloud Run service + domain mapping (analytics.tf). Off by default. Requires enable_log_export=true for the BigQuery dataset it reads."
  type        = bool
  default     = false
}

variable "metabase_image" {
  description = "Metabase container image. Public Docker Hub by default; mirror to Artifact Registry for pull reliability if desired."
  type        = string
  default     = "docker.io/metabase/metabase:v0.51.5"
}

variable "cloudsql_proxy_image" {
  description = "Cloud SQL Auth Proxy v2 image for the Metabase app-DB sidecar."
  type        = string
  default     = "gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.14.1"
}

# Alerting — see monitoring.tf. Off by default; setting an address provisions a
# notification channel, a log-based metric and the alert policy. Kept out of the
# repo because this is public: put the real value in terraform.tfvars, which is
# gitignored.
variable "sse_alert_email" {
  description = "Operator email for prod alerts (monitoring.tf: the SSE LISTEN alert and the api 5xx alert). Empty disables all alerting resources. Set it in the gitignored terraform.tfvars — never commit an address here."
  type        = string
  default     = ""
}

# AI model overrides — see the role registry in api `job_hunting/lib/ai_client.py`.
#
# Each AI role resolves its model from an env var, falling back to a default
# declared in that registry. Five roles (ANSWER_MODEL, COVER_LETTER_MODEL,
# SUMMARY_MODEL, JOB_MATCHER_MODEL, SCORE_MODEL) declare `openai:gpt-5`, which
# OpenAI has deprecated — a role left on it fails at call time with a 404
# naming the model, not with anything about configuration.
#
# THE DEFAULT IS DELIBERATE AND STAYS. It states what the role is MEANT to run
# on; restoring the option is an account change, not a code change (Doug,
# 2026-12-12). The substitute is config, which is this variable.
#
# Empty map = every role uses its registry default, so a self-hoster needs
# none of this. Keys are the role's env var; values are "provider:model" and
# may cross providers.
#
#   ai_model_overrides = {
#     SCORE_MODEL      = "openai:gpt-4o"
#     JOB_PARSER_MODEL = "anthropic:claude-haiku-4-5"
#   }
#
# Set real values in the gitignored terraform.tfvars. Reaches `api` and
# `tasks`, the two services that run AI roles. `chat` has its own CHAT_MODEL
# in run.tf and `events` runs no AI at all.
variable "ai_model_overrides" {
  description = "Per-role model overrides keyed by the role's env var, e.g. { SCORE_MODEL = \"openai:gpt-4o\" }. Empty = each role uses the api registry default."
  type        = map(string)
  default     = {}
}
