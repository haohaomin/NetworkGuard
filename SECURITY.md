# Security and privacy

Install only reviewed source from this repository. The guard runs elevated from Program Files; the tray runs with ordinary user permissions and requests elevation for configuration changes. Keep the installed directory administrator-writable only.

Do not share runtime config, logs, status JSON, backups, diagnostic output or credentials. Controller secrets are used only for verified local API requests and must not be logged. History stores only UTC timestamps, event categories and state codes. Updates are user-initiated and never execute downloaded code. SHA-256 checks release asset integrity but is not independent signing or publisher authentication.

Risky recovery (direct fallback, service restart, API DNS flush and TUN trial) is disabled by default. NetworkGuard is not a kill switch; routing changes may expose direct traffic. Never disable TLS verification.

Report vulnerabilities privately through GitHub if available; otherwise request a private reporting channel without disclosing exploit details or sensitive data.
