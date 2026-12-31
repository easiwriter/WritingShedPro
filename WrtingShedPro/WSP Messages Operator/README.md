# WSP Messages Operator

Operator app for maintaining support messages, tutorial videos and sales reports stored in Cloudflare.

## Setup

1. Enter endpoint and admin token in the app:
   - Endpoint: e.g. https://wsp-support.writingshedpro.workers.dev
   - Token: value of ADMIN_API_TOKEN configured in the worker.
2. Use Refresh to load messages.
3. In Videos tab: upload and delete tutorial videos from the `tutorials/` bucket path.
4. In Messages tab: create, edit, and archive support messages.
5. In Sales, view Apple purchases and refunds for each Studio, Manuscript Analyst and historical products. Use **Sync Apple Reports** to refresh the selected range after the Worker has been deployed.

Notes:
- Archiving keeps messages in the database.
- User-side deletion in Writing Shed Pro is per-device and local only.
- Studio totals for the four original Writer product IDs include their historical Writer purchases.
- Trial and Full Access figures remain available for historical reporting; version 24 has no core app trial.
