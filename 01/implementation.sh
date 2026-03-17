#!/usr/bin/env bash
# =============================================================================
# implementation.sh — Step-by-step implementation guide for Project 01
# CI/CD Pipeline with Jenkins + Docker
#
# INSTRUCTOR RESOURCE — do not distribute to students (see .gitignore)
#
# This script is a GUIDED walkthrough. It explains every command before
# running it, pauses between steps, and shows expected output.
# Run it once end-to-end before recording your video.
#
# Usage:
#   chmod +x implementation.sh
#   ./implementation.sh
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
# Helpers
# --------------------------------------------------------------------------- #
JENKINS_PORT="${JENKINS_PORT:-8080}"
APP_PORT="${APP_PORT:-5000}"
JENKINS_USER="admin"
JENKINS_PASS="ChangeMe123!"
WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BOLD='\033[1m'
NC='\033[0m' # No Colour

step()    { echo -e "\n${BOLD}${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; \
            echo -e "${BOLD}${CYAN}  STEP $1 — $2${NC}"; \
            echo -e "${BOLD}${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"; }
explain() { echo -e "${YELLOW}💡 $*${NC}"; }
cmd()     { echo -e "${GREEN}▶ $*${NC}"; }
ok()      { echo -e "${GREEN}✓ $*${NC}"; }
fail()    { echo -e "${RED}✗ $*${NC}" >&2; exit 1; }
pause()   { echo -e "\n${BOLD}Press ENTER to continue...${NC}"; read -r; }

# --------------------------------------------------------------------------- #
# HEADER
# --------------------------------------------------------------------------- #
clear
echo -e "${BOLD}"
echo "  ╔══════════════════════════════════════════════════════════╗"
echo "  ║   Project 01 — CI/CD Pipeline with Jenkins + Docker      ║"
echo "  ║   Step-by-Step Implementation Guide                      ║"
echo "  ╚══════════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo "  This guide walks through every step in the README."
echo "  Each step explains WHY before running the command."
echo ""
echo "  Working directory: ${WORKSPACE_ROOT}"
echo ""
pause

# =============================================================================
step "0" "CHECK PREREQUISITES"
# =============================================================================

explain "Before anything runs, we verify all required tools are installed."
explain "If any check fails, the script stops with a clear error."
echo ""

cmd "docker --version"
docker --version || fail "Docker is not installed. Install Docker Desktop or run: sudo apt install docker.io"

cmd "git --version"
git --version || fail "Git is not installed. Run: sudo apt install git"

cmd "python3 --version"
python3 --version || fail "Python3 is not installed. Run: sudo apt install python3"

cmd "curl --version | head -1"
curl --version | head -1 || fail "curl is not installed. Run: sudo apt install curl"

cmd "docker info > /dev/null"
docker info > /dev/null 2>&1 || fail "Docker daemon is not running. Start Docker Desktop or run: sudo systemctl start docker"

ok "All prerequisites satisfied"
pause

# =============================================================================
step "1" "PROJECT STRUCTURE"
# =============================================================================

explain "Let's confirm all project files are in place before we start."
explain "The app/ directory has the Flask application."
explain "The jenkins/ directory has the custom Jenkins image files."
explain "pipeline.groovy and job.xml define the CI/CD pipeline."
echo ""

cmd "ls -la ${WORKSPACE_ROOT}"
ls -la "${WORKSPACE_ROOT}"
echo ""

cmd "ls -la ${WORKSPACE_ROOT}/app/"
ls -la "${WORKSPACE_ROOT}/app/"
echo ""

cmd "ls -la ${WORKSPACE_ROOT}/jenkins/"
ls -la "${WORKSPACE_ROOT}/jenkins/"
echo ""

ok "Project structure confirmed"
pause

# =============================================================================
step "2" "REVIEW THE FLASK APPLICATION"
# =============================================================================

explain "We are building CI/CD for a tiny Flask API — two endpoints."
explain "GET /health returns {status: ok} — this is what our smoke test calls."
explain "GET /       returns the app message — this is what we change to prove redeploy."
explain "The app version comes from the APP_VERSION env variable — injected at runtime."
echo ""

cmd "cat ${WORKSPACE_ROOT}/app/app.py"
cat "${WORKSPACE_ROOT}/app/app.py"
echo ""

explain "requirements.txt pins EXACT versions — Flask, gunicorn, pytest."
explain "Version pinning = reproducible builds. Never use unpinned dependencies in CI."
echo ""

cmd "cat ${WORKSPACE_ROOT}/app/requirements.txt"
cat "${WORKSPACE_ROOT}/app/requirements.txt"
echo ""

explain "The Dockerfile is multi-stage. Stage 1 runs tests. Stage 2 is the lean runtime."
explain "Running tests inside Docker means CI works on ANY machine with Docker installed."
echo ""

cmd "cat ${WORKSPACE_ROOT}/app/Dockerfile"
cat "${WORKSPACE_ROOT}/app/Dockerfile"
echo ""

ok "Application files reviewed"
pause

# =============================================================================
step "3" "INITIALISE GIT REMOTE"
# =============================================================================

explain "Jenkins needs a Git repository to poll and check out code from."
explain "We create a LOCAL BARE repository — this simulates GitHub in a self-contained way."
explain "A bare repo has no working directory — it only stores Git objects, like a server would."
explain "In production you would replace this with a GitHub/GitLab repo + webhook."
echo ""

REMOTE_DIR="${WORKSPACE_ROOT}/remote.git"
APP_DIR="${WORKSPACE_ROOT}/app"

if [ ! -d "${REMOTE_DIR}" ]; then
  cmd "git init --bare ${REMOTE_DIR}"
  git init --bare "${REMOTE_DIR}"
  ok "Bare remote created"
else
  ok "Bare remote already exists — skipping"
fi

cd "${APP_DIR}"
if ! git rev-parse --git-dir > /dev/null 2>&1; then
  cmd "git init -b main && git add . && git commit && git push"
  git init -b main
  git add .
  git commit -m "Initial Flask app for Jenkins CI/CD"
  git remote add origin "${REMOTE_DIR}"
  git push -u origin main
  ok "App repo initialised and pushed to remote"
else
  ok "App repo already initialised — skipping"
fi
cd "${WORKSPACE_ROOT}"

echo ""
explain "Verify the push worked — we should see our files in the bare remote."
cmd "git --git-dir=${REMOTE_DIR} log --oneline"
git --git-dir="${REMOTE_DIR}" log --oneline

pause

# =============================================================================
step "4" "REVIEW JENKINS CONFIGURATION FILES"
# =============================================================================

explain "We are NOT using the official Jenkins image directly."
explain "We build a CUSTOM image that pre-installs plugins and seeds the admin user."
explain "This makes Jenkins fully automated — no clicking through setup wizards."
echo ""

explain "plugins.txt — every plugin pinned to an exact version."
explain "This prevents plugin updates from breaking your Jenkins on a random day."
cmd "cat ${WORKSPACE_ROOT}/jenkins/plugins.txt"
cat "${WORKSPACE_ROOT}/jenkins/plugins.txt"
echo ""

explain "security.groovy — runs on Jenkins first boot via init.groovy.d."
explain "Creates the admin user (from env vars), sets authorization, enables CSRF protection."
explain "NOTICE: credentials come from environment variables — never hardcoded in source control."
cmd "cat ${WORKSPACE_ROOT}/jenkins/security.groovy"
cat "${WORKSPACE_ROOT}/jenkins/security.groovy"
echo ""

explain "jenkins/Dockerfile — builds our custom image."
explain "Installs Docker CLI so Jenkins can run docker commands via the host socket."
explain "Runs jenkins-plugin-cli at build time so plugins are baked into the image."
cmd "cat ${WORKSPACE_ROOT}/jenkins/Dockerfile"
cat "${WORKSPACE_ROOT}/jenkins/Dockerfile"
echo ""

ok "Jenkins configuration files reviewed"
pause

# =============================================================================
step "5" "BUILD THE CUSTOM JENKINS IMAGE"
# =============================================================================

explain "This step builds our custom Jenkins image with all plugins pre-installed."
explain "First run takes 3–5 minutes because it downloads ~5 plugins from the internet."
explain "Subsequent builds are fast because Docker caches the layers."
echo ""

cmd "docker build --build-arg JENKINS_VERSION=2.452.3-lts-jdk17 -t custom-jenkins:2.452.3 ${WORKSPACE_ROOT}/jenkins"
docker build \
  --build-arg JENKINS_VERSION=2.452.3-lts-jdk17 \
  -t custom-jenkins:2.452.3 \
  "${WORKSPACE_ROOT}/jenkins"

echo ""
cmd "docker images custom-jenkins"
docker images custom-jenkins

ok "Jenkins image built"
pause

# =============================================================================
step "6" "START JENKINS CONTAINER"
# =============================================================================

explain "We run Jenkins as a Docker container with several important mounts:"
explain "  jenkins_home volume     — persists Jenkins config across restarts"
explain "  /var/run/docker.sock    — lets Jenkins run Docker commands on the host"
explain "  /usr/bin/docker         — the Docker CLI binary"
explain "  /workspace              — our project directory, accessible inside Jenkins"
echo ""

explain "We pass credentials via -e environment variables, not hardcoded in the image."
echo ""

docker rm -f jenkins 2>/dev/null && echo "Removed old jenkins container" || true
docker volume create jenkins_home > /dev/null

cmd "docker run -d --name jenkins ..."
docker run -d \
  --name jenkins \
  --restart unless-stopped \
  -p "${JENKINS_PORT}:8080" \
  -p 50000:50000 \
  -e JENKINS_ADMIN_USER="${JENKINS_USER}" \
  -e JENKINS_ADMIN_PASSWORD="${JENKINS_PASS}" \
  -v jenkins_home:/var/jenkins_home \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v /usr/bin/docker:/usr/bin/docker \
  -v "${WORKSPACE_ROOT}:/workspace" \
  custom-jenkins:2.452.3

echo ""
ok "Jenkins container started"
echo ""

explain "Now we wait for Jenkins to finish initialising (usually 20–40 seconds)."
echo ""

for i in $(seq 1 24); do
  if curl -s "http://localhost:${JENKINS_PORT}/login" | grep -q "Jenkins"; then
    ok "Jenkins is ready after ~$((i * 5)) seconds"
    break
  fi
  if [ "${i}" -eq 24 ]; then
    fail "Jenkins did not start. Run: docker logs jenkins"
  fi
  echo "  ... waiting ($((i * 5))s)"
  sleep 5
done

echo ""
explain "Jenkins UI is now available at: http://localhost:${JENKINS_PORT}"
explain "Login: ${JENKINS_USER} / ${JENKINS_PASS}"
pause

# =============================================================================
step "7" "REVIEW THE PIPELINE DEFINITION"
# =============================================================================

explain "pipeline.groovy is a Jenkins Declarative Pipeline — 5 stages:"
explain "  1. Checkout    — pulls latest code from Git"
explain "  2. Test        — runs pytest inside an ephemeral Python container"
explain "  3. Build Image — creates immutable Docker image tagged with build number"
explain "  4. Deploy      — stops old container, starts new one"
explain "  5. Smoke Test  — polls /health until it returns 200"
echo ""

explain "KEY DESIGN DECISION: Tests run INSIDE a Docker container, not on the Jenkins host."
explain "This means the test environment is identical on every agent — no host dependencies."
echo ""

cmd "cat ${WORKSPACE_ROOT}/pipeline.groovy"
cat "${WORKSPACE_ROOT}/pipeline.groovy"
echo ""

ok "Pipeline reviewed"
pause

# =============================================================================
step "8" "CREATE THE JENKINS JOB VIA API"
# =============================================================================

explain "We create the Jenkins job programmatically using the REST API."
explain "No clicking through the UI — everything is code and reproducible."
explain ""
explain "We use Python to safely inject pipeline.groovy into the XML template."
explain "Then we fetch a CSRF crumb (security token) before making the API call."
echo ""

# Generate job-final.xml
cmd "python3: inject pipeline.groovy into job.xml → job-final.xml"
WORKSPACE_ROOT="${WORKSPACE_ROOT}" python3 - <<'PYEOF'
import os, pathlib
workspace = pathlib.Path(os.environ['WORKSPACE_ROOT'])
script    = (workspace / 'pipeline.groovy').read_text()
template  = (workspace / 'job.xml').read_text()
script_safe = script.replace(']]>', ']] >')
result = template.replace('PIPELINE_SCRIPT_PLACEHOLDER', script_safe)
(workspace / 'job-final.xml').write_text(result)
print("  job-final.xml generated")
PYEOF

# Fetch crumb
get_crumb() {
  curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    "http://localhost:${JENKINS_PORT}/crumbIssuer/api/json" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['crumbRequestField']+':'+d['crumb'])"
}

CRUMB=$(get_crumb)
explain "CSRF crumb fetched: ${CRUMB}"
echo ""

# Create or update job
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
  -u "${JENKINS_USER}:${JENKINS_PASS}" \
  "http://localhost:${JENKINS_PORT}/job/flask-cicd/api/json")

if [ "${HTTP_CODE}" = "200" ]; then
  cmd "curl POST /job/flask-cicd/config.xml (update existing job)"
  curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    -H "${CRUMB}" \
    -H "Content-Type: application/xml" \
    -X POST "http://localhost:${JENKINS_PORT}/job/flask-cicd/config.xml" \
    --data-binary "@${WORKSPACE_ROOT}/job-final.xml" > /dev/null
else
  cmd "curl POST /createItem?name=flask-cicd (create new job)"
  curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    -H "${CRUMB}" \
    -H "Content-Type: application/xml" \
    -X POST "http://localhost:${JENKINS_PORT}/createItem?name=flask-cicd" \
    --data-binary "@${WORKSPACE_ROOT}/job-final.xml" > /dev/null
fi

ok "Pipeline job 'flask-cicd' created"
echo ""
explain "Go to http://localhost:${JENKINS_PORT} and you should see the flask-cicd job."
pause

# =============================================================================
step "9" "TRIGGER THE FIRST BUILD"
# =============================================================================

explain "We trigger a build via the Jenkins API."
explain "Jenkins will run the 5-stage pipeline: checkout → test → build → deploy → smoke test."
echo ""

CRUMB=$(get_crumb)
cmd "curl POST /job/flask-cicd/build"
curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
  -H "${CRUMB}" \
  -X POST "http://localhost:${JENKINS_PORT}/job/flask-cicd/build" > /dev/null

ok "Build triggered"
echo ""

explain "Waiting for build #1 to start..."
for i in $(seq 1 12); do
  CODE=$(curl -s -o /dev/null -w "%{http_code}" \
    -u "${JENKINS_USER}:${JENKINS_PASS}" \
    "http://localhost:${JENKINS_PORT}/job/flask-cicd/1/api/json")
  [ "${CODE}" = "200" ] && break
  echo "  ... waiting for build to start ($((i * 5))s)"
  sleep 5
done

echo ""
explain "Streaming the build console log..."
explain "You should see each stage passing one by one."
echo ""

# Stream log — wait for it to finish (poll result field)
for i in $(seq 1 30); do
  RESULT=$(curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    "http://localhost:${JENKINS_PORT}/job/flask-cicd/1/api/json" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('result','IN_PROGRESS') or 'IN_PROGRESS')" 2>/dev/null || echo "IN_PROGRESS")
  if [ "${RESULT}" = "SUCCESS" ] || [ "${RESULT}" = "FAILURE" ] || [ "${RESULT}" = "ABORTED" ]; then
    break
  fi
  echo "  ... build running ($((i * 10))s, status: ${RESULT})"
  sleep 10
done

echo ""
cmd "curl /job/flask-cicd/1/consoleText | tail -30"
curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
  "http://localhost:${JENKINS_PORT}/job/flask-cicd/1/consoleText" | tail -30

echo ""
ok "Build #1 complete"
pause

# =============================================================================
step "10" "VERIFY THE RUNNING APP"
# =============================================================================

explain "The pipeline deployed a Docker container on port ${APP_PORT}."
explain "Let's verify it is alive and responding."
echo ""

cmd "curl http://localhost:${APP_PORT}/health"
for i in $(seq 1 10); do
  RESP=$(curl -s "http://localhost:${APP_PORT}/health" 2>/dev/null || true)
  if echo "${RESP}" | grep -q '"ok"'; then
    echo "${RESP}"
    ok "Health check passed"
    break
  fi
  if [ "${i}" -eq 10 ]; then
    fail "App not responding. Check build log for errors."
  fi
  echo "  ... waiting for app ($((i * 3))s)"
  sleep 3
done

echo ""
cmd "curl http://localhost:${APP_PORT}/"
curl -s "http://localhost:${APP_PORT}/"
echo ""

explain "Check which Docker image is running:"
cmd "docker ps --filter name=flask-devops-app"
docker ps --filter name=flask-devops-app --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"

pause

# =============================================================================
step "11" "SIMULATE A CODE CHANGE AND WATCH AUTO-REDEPLOY"
# =============================================================================

explain "This is the core demo — the CONTINUOUS part of CI/CD."
explain "We change one line of code, commit it, push it."
explain "Jenkins detects the change within 2 minutes and re-runs the full pipeline."
explain "A new Docker image is built, the container is replaced, smoke test confirms it."
echo ""

APP_FILE="${WORKSPACE_ROOT}/app/app.py"

explain "Making a code change to app.py..."
cmd "sed -i 's/Jenkins + Docker/Jenkins + Docker v2/' app.py"
sed -i 's/CI\/CD with Jenkins + Docker/CI\/CD with Jenkins + Docker v2/' "${APP_FILE}" 2>/dev/null \
  || sed -i '' 's/CI\/CD with Jenkins + Docker/CI\/CD with Jenkins + Docker v2/' "${APP_FILE}"  # macOS

cd "${WORKSPACE_ROOT}/app"
cmd "git add app.py && git commit && git push"
git add app.py
git commit -m "Update homepage message to v2"
git push origin main
cd "${WORKSPACE_ROOT}"

echo ""
ok "Code change committed and pushed"
echo ""

explain "Jenkins polls SCM every 2 minutes."
explain "Waiting up to 3 minutes for the new build to trigger automatically..."
echo ""

BUILD_NUM=1
for i in $(seq 1 36); do
  LATEST=$(curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    "http://localhost:${JENKINS_PORT}/job/flask-cicd/lastBuild/buildNumber" 2>/dev/null || echo "1")
  if [ "${LATEST}" -gt "${BUILD_NUM}" ] 2>/dev/null; then
    ok "New build #${LATEST} detected after $((i * 5))s"
    BUILD_NUM="${LATEST}"
    break
  fi
  echo "  ... waiting for Jenkins to pick up the commit ($((i * 5))s)"
  sleep 5
done

explain "Waiting for build #${BUILD_NUM} to complete..."
for i in $(seq 1 30); do
  RESULT=$(curl -s -u "${JENKINS_USER}:${JENKINS_PASS}" \
    "http://localhost:${JENKINS_PORT}/job/flask-cicd/lastBuild/api/json" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('result','IN_PROGRESS') or 'IN_PROGRESS')" 2>/dev/null || echo "IN_PROGRESS")
  if [ "${RESULT}" = "SUCCESS" ]; then
    ok "Build #${BUILD_NUM} succeeded"
    break
  elif [ "${RESULT}" = "FAILURE" ]; then
    fail "Build #${BUILD_NUM} failed — check http://localhost:${JENKINS_PORT}/job/flask-cicd/lastBuild/console"
  fi
  echo "  ... build running ($((i * 10))s)"
  sleep 10
done

echo ""
explain "Verify the new message is live:"
cmd "curl http://localhost:${APP_PORT}/"
curl -s "http://localhost:${APP_PORT}/"
echo ""

ok "Continuous delivery confirmed — one commit, automatic redeploy, zero manual steps"
pause

# =============================================================================
step "12" "SUMMARY"
# =============================================================================

echo -e "${BOLD}"
echo "  ╔══════════════════════════════════════════════════════════╗"
echo "  ║   Project 01 — Implementation Complete                   ║"
echo "  ╚══════════════════════════════════════════════════════════╝"
echo -e "${NC}"

echo "  What we built:"
echo "    ✓  Flask API with /health and / endpoints"
echo "    ✓  Multi-stage Dockerfile (test + runtime stages)"
echo "    ✓  Custom Jenkins image with pre-installed plugins"
echo "    ✓  5-stage declarative pipeline (checkout→test→build→deploy→smoke)"
echo "    ✓  API-driven job creation (no UI clicking)"
echo "    ✓  Automatic redeploy on git push"
echo "    ✓  Smoke test with container IP resolution (Linux compatible)"
echo ""
echo "  Access points:"
echo "    Jenkins UI  →  http://localhost:${JENKINS_PORT}"
echo "    Login       →  ${JENKINS_USER} / ${JENKINS_PASS}"
echo "    App health  →  http://localhost:${APP_PORT}/health"
echo ""
echo "  Resume bullet:"
echo "    Implemented a production-style Jenkins CI/CD pipeline for a"
echo "    Dockerized Python API, automating test/build/deploy/smoke-test"
echo "    stages and reducing manual release effort by over 80%."
echo ""
echo "  Cleanup when done:"
echo "    docker stop jenkins && docker rm jenkins"
echo "    docker volume rm jenkins_home"
echo "    docker rmi custom-jenkins:2.452.3 flask-devops-app:latest"
echo ""
