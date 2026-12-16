# Kanban Dashboard – Dockerized CI/CD on AWS (Jenkins + Docker + EC2)

GitHub → Jenkins → Docker build → Docker Hub → EC2 (blue-green) → health validation

# 1. Application
- Stack: React 18 + TypeScript + Vite + Tailwind (static SPA, data in browser `localStorage`)
- Local run: `npm ci && npm run dev` → http://localhost:5173
- Production build: `npm run build` → static files in `dist/`
- Env variables / secrets: **none required**
- In the container: nginx (unprivileged) serves `dist/` on **port 8080**

## 2. Docker
| Item | Choice |
|---|---|
| Build | Multi-stage: `node:22-alpine` (build) → `nginxinc/nginx-unprivileged:alpine` (runtime) |
| User | Non-root (`USER nginx`, uid 101) |
| Ports | Only `8080` exposed |
| Health | `HEALTHCHECK` hits `/healthz` every 15 s |
| Hardening | `.dockerignore`, `--cap-drop ALL`, `no-new-privileges`, pids limit, no secrets in image |

```bash
docker build -t kanban-dashboard:local .
docker run -d -p 8081:8080 --name kanban-test kanban-dashboard:local
curl -i http://localhost:8081/
```

## 3. AWS
- EC2: Ubuntu 22.04/24.04, **t3.small** (2 vCPU / 2 GB), 20 GB gp3
- Security Group:

| Port | Source | Purpose |
|---|---|---|
| 22 | My IP only | SSH |
| 8080 | Open (GitHub webhook needs it) – or GitHub hook IP ranges | Jenkins UI + webhook |
| 80 | 0.0.0.0/0 | Application |

- Bootstrap: `bash deploy/ec2-setup.sh` (Docker, Java, Jenkins, swap, permissions)

## 4. Jenkins
Plugins: Git, GitHub, Pipeline, Docker Pipeline, Credentials Binding.
Credentials (Manage Jenkins → Credentials): `dockerhub-creds` (Username with password → Docker Hub access token).
Job: Pipeline → "Pipeline script from SCM" → this repo → `Jenkinsfile`; enable "GitHub hook trigger".
Webhook: GitHub repo → Settings → Webhooks → `http://<EC2_PUBLIC_IP>:8080/github-webhook/` (application/json, push events).

## 5. Pipeline stages
Checkout → Docker Build (tag `<build>-<sha>`) → Image Security Checks → Registry Push → Deploy to EC2 → Health Check → post (success/failure diagnostics).

## 6. Zero-downtime strategy (blue-green)
`kanban-edge` (nginx) is the only container on port 80. `deploy/deploy.sh` starts the idle colour (blue/green), waits for Docker `healthy`, checks the HTML, then repoints the edge proxy and reloads it (no dropped connections), verifies via port 80, and only then removes the old colour. Any failure removes the new container and leaves the old one serving = automatic rollback. Response header `X-Served-By` shows the active colour.

## 7. Resource limits
| Container | Memory | CPU | Why |
|---|---|---|---|
| kanban-blue/green | 128 MB | 0.5 | Static nginx idles at ~10–20 MB; 128 MB gives headroom |
| kanban-edge | 64 MB | 0.25 | Proxy only |
Leaves ~1.5 GB of the 2 GB host for Jenkins (JVM) and image builds.

## 8. Demonstrating a failed deploy
Run the job with **SIMULATE_FAILURE = true**. The new container is forced unhealthy, the stage fails, and the previous version keeps serving.

## 9. Links
- App: http://<EC2_PUBLIC_IP>/
- Docker Hub: https://hub.docker.com/r/<user>/kanban-dashboard

jenkins run check
