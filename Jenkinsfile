pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
        timeout(time: 20, unit: 'MINUTES')
    }

    triggers { githubPush() }          // fired by the GitHub webhook

    parameters {
        booleanParam(name: 'SIMULATE_FAILURE', defaultValue: false,
                     description: 'Demo only: make the new container report unhealthy to prove the failure/rollback path')
    }

    environment {
        // >>> CHANGE THIS to your Docker Hub namespace <<<
        IMAGE_REPO     = 'YOUR_DOCKERHUB_USERNAME/kanban-dashboard'
        REGISTRY_CREDS = 'dockerhub-creds'      // Jenkins credential ID (Username + Password/Token)
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.GIT_SHA   = sh(returnStdout: true, script: 'git rev-parse --short=7 HEAD').trim()
                    env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_SHA}"
                    env.IMAGE     = "${env.IMAGE_REPO}:${env.IMAGE_TAG}"
                }
                echo "Building ${env.IMAGE}"
            }
        }

        stage('Docker Build') {
            steps {
                sh 'docker build --pull -t "$IMAGE" -t "$IMAGE_REPO:latest" .'
            }
        }

        stage('Image Security Checks') {
            steps {
                sh '''
                    set -e
                    USER_CFG=$(docker inspect -f '{{.Config.User}}' "$IMAGE")
                    echo "Container user: [$USER_CFG]"
                    case "$USER_CFG" in ""|0|root) echo "FAIL: image runs as root"; exit 1;; esac
                    echo "Exposed ports: $(docker inspect -f '{{json .Config.ExposedPorts}}' "$IMAGE")"
                    if docker history --no-trunc "$IMAGE" | grep -Eiq 'password|secret|token|aws_access'; then
                      echo "FAIL: possible secret in image history"; exit 1
                    fi
                    echo "OK: non-root user, no obvious secrets in layers"
                '''
            }
        }

        stage('Registry Push') {
            steps {
                withCredentials([usernamePassword(credentialsId: env.REGISTRY_CREDS,
                                                  usernameVariable: 'REG_USER',
                                                  passwordVariable: 'REG_PASS')]) {
                    sh '''
                        echo "$REG_PASS" | docker login -u "$REG_USER" --password-stdin
                        docker push "$IMAGE"
                        docker push "$IMAGE_REPO:latest"
                        docker logout
                    '''
                }
            }
        }

        stage('Deploy to EC2') {
            steps {
                // Jenkins runs on the EC2 host itself, so deploy is local (blue-green).
                sh '''
                    chmod +x deploy/deploy.sh
                    SIMULATE_FAILURE="$SIMULATE_FAILURE" deploy/deploy.sh "$IMAGE"
                '''
            }
        }

        stage('Health Check') {
            steps {
                sh '''
                    set -e
                    ACTIVE=$(cat /opt/kanban-deploy/active)
                    echo "--- docker ps"
                    docker ps --filter "name=kanban" --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
                    echo "--- HEALTHCHECK status"
                    STATUS=$(docker inspect -f '{{.State.Health.Status}}' "kanban-$ACTIVE")
                    echo "kanban-$ACTIVE => $STATUS"
                    [ "$STATUS" = "healthy" ]
                    echo "--- curl"
                    curl -fsSI http://127.0.0.1/ | head -n 8
                    curl -fsS http://127.0.0.1/ | grep -q 'id="root"'
                    echo "VALIDATION PASSED"
                '''
            }
        }
    }

    post {
        success {
            echo "SUCCESS: ${env.IMAGE} is live."
        }
        failure {
            echo 'FAILURE: deploy.sh keeps traffic on the previous container (automatic rollback). Diagnostics follow.'
            sh '''
                docker ps -a --filter "name=kanban" --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}' || true
                echo "Currently serving: $(cat /opt/kanban-deploy/active 2>/dev/null || echo none)"
                curl -fsSI http://127.0.0.1/ | head -n 5 || echo "WARNING: app not reachable"
            '''
        }
        always {
            sh 'docker image prune -f || true'
        }
    }
}
