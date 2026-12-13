#!/usr/bin/env bash
# One-time bootstrap for Ubuntu 22.04/24.04 EC2 (use t3.small or bigger).
set -euo pipefail

sudo apt-get update
sudo apt-get install -y docker.io git curl ca-certificates fontconfig openjdk-17-jre

# 2 GB swap so Jenkins + builds don't OOM on small instances
if ! swapon --show | grep -q swapfile; then
  sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile
  sudo mkswap /swapfile && sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
fi

# Jenkins (check https://www.jenkins.io/doc/book/installing/linux/ if the key URL has changed)
sudo wget -O /usr/share/keyrings/jenkins-keyring.asc https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" \
  | sudo tee /etc/apt/sources.list.d/jenkins.list >/dev/null
sudo apt-get update
sudo apt-get install -y jenkins

# Let Jenkins talk to Docker; give it the deploy state dir
sudo usermod -aG docker jenkins
sudo usermod -aG docker "$USER"
sudo mkdir -p /opt/kanban-deploy && sudo chown -R jenkins:jenkins /opt/kanban-deploy

sudo systemctl enable --now docker jenkins
sudo systemctl restart jenkins

echo "Initial Jenkins admin password:"
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
