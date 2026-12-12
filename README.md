# CRM release and LMS/CRM Nginx configuration

This repository demonstrates a GitHub Actions release workflow with PM2, automatic and manual rollback, and Nginx configurations for a Laravel LMS and a Node.js CRM. The small Express app provides a runnable health endpoint. All paths and hostnames are examples.

## Run the demo locally

Use Node.js 24 and run these commands from the repository root.

```bash
npm ci
npm run lint
npm test
npm start
```

Open http://127.0.0.1:4000/health to see the demo version. The tests cover the demo HTTP contract. Use a Linux staging host to verify PM2 reload, SSH deployment, rollback, Nginx and PHP-FPM together.

## App contract

- Use the same Node.js 24 major version in CI and on the host. The repository contains a root `server.js`, `package-lock.json`, and working `npm run lint` and `npm test` scripts. The server uses `npm ci --omit=dev` for the production release. An app that needs a build step should add that step before packaging the release.
- Bind Express to `process.env.HOST` and `process.env.PORT`. Send `process.send?.('ready')` when the HTTP listener and essential dependencies are ready. Handle `SIGINT` by draining requests and closing clients within the PM2 grace period. Persist sessions and shared state outside workers. Applications using Socket.IO long-polling need a routing strategy that keeps affinity and a shared adapter.
- Respond to `GET /health` with HTTP 200 and a JSON body containing `status: "ok"` and `release: process.env.RELEASE_SHA` when ready. Return HTTP 503 when dependencies required to serve traffic are unavailable. Keep the health route reachable on loopback and avoid returning credentials or detailed dependency errors.
- Keep secrets, local uploads, logs, and other mutable files outside release directories. Use backward-compatible database changes so the previous application build can run safely after a rollback.

## GitHub and Linux setup

1. Copy the workflow into `.github/workflows/` in the existing app repository. Protect `main` with required pull requests and the `CRM lint and tests` check from GitHub Actions. Ensure that direct pushes and bypass permissions are restricted. Limit the GitHub `production` environment to `main`.
2. Configure these production environment secrets, using placeholder names until the reviewer has a test host.

   | Secret | Value |
   |---|---|
   | `CRM_SSH_HOST` | Hostname of the Linux deploy target using SSH port 22 |
   | `CRM_SSH_USER` | Dedicated account such as `crm-deploy` |
   | `CRM_SSH_KEY` | Private key for the deployment account |
   | `CRM_SSH_KNOWN_HOSTS` | Host public-key entry verified using a trusted source |
   | `CRM_DEPLOY_ALERT_WEBHOOK` | Slack incoming webhook for the on-call channel |

3. Provision a dedicated non-root deploy account, Node.js, PM2, `curl`, GNU coreutils, `tar`, and the util-linux `flock` command. Ensure `node`, `npm`, and `pm2` are in that account's noninteractive SSH `PATH`. Limit inbound SSH to approved ingress and restrict the deployment key with `restrict` in `authorized_keys`. The deploy user needs no sudo access.
4. Create `/opt/correm/crm`, its `releases` directory, and its `shared` directory with write access for the deploy account. Install `ops/` at `/opt/correm/crm/ops/` as reviewed host-side code. Keep its owner and parent permissions restricted, mark the scripts executable (`chmod 0750 ops/{deploy,rollback}.sh`), and create `/opt/correm/crm/shared/app.env` with mode `0600` and the staging runtime variables. For a new deployment, let the pipeline create `current`. For an existing deployment, rehearse the transition and have the previous version available during cutover.
5. Configure the dedicated user's PM2 startup through systemd and run `pm2 save` after the first healthy release. PM2 workers always start through the stable `ops/start-release.cjs` entry point. Each worker resolves `current` to a concrete release path once at startup, allowing existing workers to finish in their own release directory.
6. Set the repository variable `CRM_DEPLOY_ENABLED` to `true` only after provisioning the initial Linux staging target and configuring the environment secrets. The public demo runs CI by default. Once opted in, a push to `main` deploys automatically after the checks pass. The pipeline streams the exact tested commit over SSH, installs the locked dependencies in an inactive directory, updates `current` atomically, reloads PM2 workers and requires three matching health responses. A failed activation restores and verifies the prior release where one exists. The workflow is marked failed and sends an alert even when rollback succeeds. Deploy and manual rollback share one host lock. On success the script retains five healthy releases once five exist, including the immediately previous active release. It preserves a failed candidate for investigation if recovery cannot be verified.

## Manual rollback

Run as the deploy user on the host. `rollback.sh` runs independently of GitHub Actions and uses the installed helper and PM2 configuration. With no argument it selects the newest healthy release older than the current release. You can supply an explicit retained release name.

```bash
cd /opt/correm/crm
./ops/rollback.sh
# To target a retained release, replace the example directory name.
./ops/rollback.sh 20261211T120000Z-1234567890-1
readlink current
curl --fail --silent http://127.0.0.1:4000/health
```

## Nginx setup

- Install `nginx/correm.conf` inside the active `http` include directory on the host. Update the DNS names, cert paths, LMS public directory and PHP-FPM socket to match the host. The config assumes direct Internet ingress and IPv4 listeners. Behind another proxy, restrict trusted real-IP sources before relying on rate limits and forwarded client addresses. Configure the Express trust-proxy setting for the trusted local Nginx hop.
- In the dedicated LMS PHP-FPM pool, use `php_admin_value[upload_max_filesize] = 25M` and `php_admin_value[post_max_size] = 26M`. Apply the 25 MiB per-file limit in Laravel. The 26 MiB request limit leaves headroom for multipart overhead for one 25 MiB upload. Confirm the assignment's interpretation of MB and test with the expected form fields on the staging route.
- Add public routes for static assets only under the gzip-enabled locations. Review the CSP against both apps before rollout. Use compatible nonces or hashes if an app requires inline content. WebSocket clients should send a ping within the proxy's 75-second idle timeout and reconnect after a worker drains.
- Validate before reload with `sudo nginx -t && sudo systemctl reload nginx`. A Linux host must have the configured certificate, key and FPM pool available. Keep access and error logs restricted and configure rotation. Request query strings are omitted from access logs by design.

## Staging acceptance checks

1. Open a PR with a lint or test failure and confirm the merge is blocked. Restore green checks, merge and verify the expected release SHA on the host.
2. Make continuous safe HTTP requests during a known-good deploy and record any errors. Deploy a build that returns HTTP 503 from `/health` in staging. Check that the workflow fails, the alert arrives, the `current` link matches the prior directory, and `/health` reports the prior SHA.
3. Test a manual rollback to a retained release. Deploy several successful releases in staging and confirm the retention cap. Use ordinary app traffic during reload to check latency and dropped requests.
4. Confirm both HTTP redirects, HTTPS headers, a 25 MiB LMS test upload, a CRM WebSocket upgrade, and 429 responses from repeated `/api/login` requests. Verify unrelated routes remain outside this rate limit. Use test data and test credentials.

[GitHub branch protection](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches#require-status-checks-before-merging), [PM2 cluster mode](https://pm2.keymetrics.io/docs/usage/cluster-mode/), [PM2 readiness and shutdown](https://pm2.keymetrics.io/docs/usage/signals-clean-restart/), [NGINX request limiting](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html), [NGINX WebSocket proxying](https://nginx.org/en/docs/http/websocket.html)
