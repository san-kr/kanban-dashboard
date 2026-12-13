# Evidence Checklist (save screenshots to /evidence in the repo)

| # | Stage | Command / screen to capture | File name |
|---|---|---|---|
| 1 | App setup | `npm ci && npm run dev`, then `curl -i http://localhost:5173` + browser screenshot; note port 5173, no env vars | 01-local-run.png |
| 2 | Docker build | `docker build -t kanban-dashboard:local .` success + `docker images` (size) | 02-docker-build.png |
| 3 | Container run | `docker run -d -p 8081:8080 ...`, `curl -i localhost:8081`, browser | 03-container-run.png |
| 4 | Security | `docker inspect -f '{{.Config.User}}' kanban-dashboard:local` (nginx) and `docker history --no-trunc` (no secrets); optional `trivy image` / `docker scout` | 04-security.png |
| 5 | Registry | Docker Hub repo page showing tags like `12-ab12cd3` | 05-dockerhub-tags.png |
| 6 | Clean pull | On EC2: `docker pull <user>/kanban-dashboard:<tag>` and run | 06-clean-pull.png |
| 7 | AWS | EC2 instance details + Security Group inbound rules | 07-ec2.png, 07-sg.png |
| 8 | Jenkins | Jenkins UI on :8080, plugins installed, credentials list (IDs only), job config | 08-jenkins-*.png |
| 9 | Pipeline pass | Stage View all green + console log (confirm secrets masked `****`) | 09-pipeline-pass.png |
| 10 | Webhook | GitHub webhook "Recent Deliveries" 200 + build "Started by GitHub push" | 10-webhook.png |
| 11 | Validation | `docker ps`, `docker inspect -f '{{.State.Health.Status}}' kanban-<colour>`, `curl -I http://<EC2_IP>/` | 11-validation.png |
| 12 | Failure demo | Run with SIMULATE_FAILURE=true: red stage, console log, app still reachable | 12-pipeline-fail.png |
| 13 | Logs | `docker logs kanban-<colour>`, `docker logs kanban-edge`, build history list | 13-logs.png |
| 14 | Limits | `docker inspect -f '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}' kanban-<colour>` and `docker stats --no-stream` | 14-limits.png |
| 15 | Zero downtime | Terminal 1: `while true; do curl -sI http://<EC2_IP>/ \| grep -E "HTTP\|X-Served-By"; sleep 0.5; done` while a build deploys; show the colour flip with no failed requests | 15-zero-downtime.png |
