# Repository Guidelines for Agents

## Commit Messages (Required)

Always use **[Conventional Commits](https://www.conventionalcommits.org/)** for every commit in this repository:

```text
<type>(<optional-scope>): <short imperative summary>
```

- **Types:** `feat`, `fix`, `chore`, `docs`, `refactor`, `perf`, `style`, `ci`, `revert`
- **Scopes:** Use the service or subsystem name when applicable (e.g., `immich`, `frigate`, `homepage`, `traefik`, `backup`, `infra`, `monitoring`).
- **Examples:**
  - `feat(immich): move stack into homelab compose`
  - `fix(frigate): disable object detection for low-CPU NVR mode`
  - `chore(homepage): update Immich URL to Traefik subdomain`
  - `docs(agents): add conventional commit guidelines`

## Secrets & Security

- **Never commit secrets, passwords, API keys, tokens, or `.env` files.**
- Reference secrets via environment variables (`${VAR}`) defined in `.env` (which is gitignored and synced to 1Password via `scripts/update_op.sh` / `scripts/restore_env.sh`).
- Always verify diffs for hardcoded secrets before committing, and never skip or bypass the `gitleaks` pre-commit hook (`--no-verify` is disallowed).

## Homelab & Docker Compose Conventions

- Define services in `services/<name>.yml` and wire them into `compose.yml` under `include:`.
- Expose web services through Traefik on the external `belvale` network using `Host(\`<service>.${DOMAIN}\`)`, entrypoint `websecure`, and `tls=true`. If a container joins multiple networks, set `traefik.docker.network=belvale`.
- Keep large/mutable service data (databases, media, logs) outside the git repository so `git status` stays clean and backups remain separate from config.
- Validate changes with `docker compose config --quiet` before restarting services.
