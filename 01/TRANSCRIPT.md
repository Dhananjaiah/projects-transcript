# INSTRUCTOR TRANSCRIPT — Project 01
# CI/CD Pipeline with Jenkins + Docker
# Udemy / YouTube Recording Script
#
# PRIVATE — do not distribute to students (see .gitignore)
# Estimated video length: 22–26 minutes
# ─────────────────────────────────────────────────────────────────────────────

---

## SEGMENT 0 — HOOK (0:00 – 0:45)

**[ON SCREEN: Terminal with a git push command running, then a browser showing Jenkins pipeline stages going green one by one, then curl hitting /health returning {"status":"ok"}]**

"Stop manually deploying your apps.

Right now, somewhere, a developer is SSHing into a server, running a git pull, restarting a process, and praying it works. That is how outages happen. That is how you fail interviews.

In this tutorial, I am going to show you how to build a fully automated CI/CD pipeline from scratch using Jenkins and Docker — the same pattern used at companies like Netflix, Spotify, and Amazon.

By the end, you will push one line of code, and watch tests run, a Docker image build, a container deploy, and a health check pass — all without touching a server.

Let's get into it."

---

## SEGMENT 1 — WHAT YOU WILL LEARN (0:45 – 2:00)

**[ON SCREEN: Slide or text overlay listing the learning outcomes]**

"Here is exactly what we are covering today.

First, you will understand what a CI/CD pipeline actually does — not the marketing definition, the engineering one.

Second, you will build a custom Jenkins image that sets itself up automatically. No clicking through setup wizards. No snowflake configuration. Everything is code.

Third, you will write a five-stage declarative pipeline: checkout, test, build, deploy, and smoke test. Each stage has a real purpose and you will understand why the order matters.

Fourth, I will show you the most common failure points — Docker socket permissions, CSRF tokens, Linux versus Mac networking — and exactly how to fix them.

And fifth, you will know how to answer the six Jenkins interview questions that come up in every senior DevOps round.

The project runs entirely on your local machine using Docker. You do not need a cloud account or a VM — if Docker is running on your laptop, you are ready to go.

Let's look at the architecture first."

---

## SEGMENT 2 — ARCHITECTURE WALKTHROUGH (2:00 – 5:00)

**[ON SCREEN: Architecture diagram from README.md — either rendered or in a drawing tool]**

"Let me walk you through the full picture before we write a single line.

On the far left, we have the developer — that is you. You make a code change, commit it, and push it to a Git repository. In this lab we use a local bare repository. In production this is GitHub, GitLab, or Bitbucket, and you would use webhooks instead of polling.

The Git remote sits in the middle. This is the single source of truth for source code. Jenkins watches it.

Now, Jenkins runs inside a Docker container on your local machine. This is important — Jenkins itself is containerized. That means you can version-control its configuration, rebuild it from scratch in minutes, and deploy it anywhere.

Inside Jenkins, we have a declarative pipeline with five stages. I'll explain each one in detail when we get there, but notice the flow: code comes in at the top, passes through a quality gate — tests — and only if tests pass does a Docker image get built. The image is then deployed as a running container, and finally a smoke test pings the health endpoint to confirm the app is actually alive.

The app container runs on the same host, exposed on port 5000. It is a Python Flask API — deliberately simple so we can keep all our focus on the platform, not the application code.

One thing to notice: Jenkins talks to Docker using the host's Docker socket. Jenkins itself does not have a Docker daemon. It borrows the host's daemon through that socket mount. This is a common pattern you will see in real environments, and interviewers often ask about the security implications — we will cover that.

Okay, let's build this."

---

## SEGMENT 3 — STEP 0 AND 1: FLASK APP (5:00 – 8:30)

**[ON SCREEN: Terminal. Running commands from Step 0 and Step 1 of the README]**

"Start by creating your workspace directory and the app and jenkins subdirectories.

```bash
mkdir -p ~/devops-series/01-cicd-jenkins-docker
cd ~/devops-series/01-cicd-jenkins-docker
mkdir -p app jenkins
```

Good. Now let's create the Flask application.

Open app/app.py. This is a two-endpoint API — a home endpoint and a health endpoint.

Notice a few things. We use structured logging with Python's built-in logging module — that means logs are parseable by tools like Splunk or CloudWatch. We read the app version from an environment variable with a fallback default. That is how you inject version metadata at runtime without rebuilding the image.

The health endpoint is critical. Every production service should have one. It is what Kubernetes uses for liveness probes, what load balancers use for routing decisions, and what our smoke test will call in the pipeline.

Now app/requirements.txt. We pin every version exactly. Flask 3.0.3, gunicorn 22.0.0, pytest 8.2.2. Version pinning makes builds deterministic. If you leave these unpinned, your build might work today and break tomorrow when a new version with a breaking change gets released. Interviewers specifically ask about this.

Now the test file, app/test_app.py. We have four tests. Two for the health endpoint, two for home. Each test uses a pytest fixture that creates a test client from our Flask app. Notice we are not spinning up a real server — we use Flask's built-in test client. This is fast, deterministic, and has no external dependencies.

And finally the Dockerfile. This is a multi-stage build. Stage one installs everything and runs the tests. Stage two is the runtime — it is a clean image with only production dependencies and the app code. It runs as a non-root user called appuser. It has a HEALTHCHECK so Docker itself can tell us when the container is healthy.

The reason we test inside the Dockerfile — in the test stage — is for portability. Any CI system can build this image and tests will run. You are not dependent on the CI host having the right Python version installed."

---

## SEGMENT 4 — STEP 2: GIT REMOTE (8:30 – 10:30)

**[ON SCREEN: Terminal. Running git commands from Step 2]**

"Let's set up version control.

```bash
cd ~/devops-series/01-cicd-jenkins-docker/app
git init -b main
git add .
git commit -m "Initial Flask app for Jenkins CI/CD"
```

Now we create a bare remote repository. A bare repo has no working tree — it only stores the Git objects. This is what GitHub and GitLab serve behind the scenes. In our lab, we simulate this locally.

```bash
cd ..
git init --bare remote.git
cd app
git remote add origin ../remote.git
git push -u origin main
```

You should see the branch set up to track origin/main.

In production, you would replace remote.git with your GitHub repo URL, configure a personal access token or deploy key, and set up a webhook instead of SCM polling. Webhooks are always preferred — polling is just easier for local labs."

---

## SEGMENT 5 — STEP 3: CUSTOM JENKINS IMAGE (10:30 – 14:30)

**[ON SCREEN: Terminal. Editing files in jenkins/, then docker build]**

"This is the part that separates engineers who understand CI from those who just use it.

We are building a custom Jenkins image — not pulling the official image and clicking through setup. Every setting is code.

plugins.txt declares the plugins we need with exact versions. workflow-aggregator is the Pipeline plugin. git connects to our repo. docker-workflow lets us run Docker commands inside stages. credentials-binding is for secure secret injection. blueocean gives us the visual pipeline UI. junit lets us publish test results as a trend graph.

Here is the interview insight: plugin pinning matters in Jenkins for the same reason package pinning matters in Python — an automatic plugin update has broken Jenkins in production before. Pin your versions.

security.groovy is the initialization script that runs on first boot. It creates the admin user — reading credentials from environment variables, not hardcoded — sets the authorization strategy to require login, and enables CSRF protection. That last point is important. CSRF protection generates a crumb token that must be included in every API call. Some tutorials disable this for convenience. We enable it because that is what production looks like, and you need to know how to work with it.

Now the jenkins/Dockerfile. It installs git and the Docker CLI. Notice we add the jenkins user to the docker group so it can access the socket mount. Then we copy plugins.txt and run jenkins-plugin-cli to pre-install plugins at image build time. We copy the security script into init.groovy.d so Jenkins runs it on startup. And we set JAVA_OPTS to skip the setup wizard.

Let's build and run it.

```bash
cd jenkins
docker build -t custom-jenkins:2.452.3 .
```

This takes a couple of minutes the first time because it downloads plugins. Watch the output — you will see each plugin being installed.

```bash
docker volume create jenkins_home
docker run -d --name jenkins \
  --restart unless-stopped \
  -p 8080:8080 -p 50000:50000 \
  -e JENKINS_ADMIN_USER=admin \
  -e JENKINS_ADMIN_PASSWORD=ChangeMe123! \
  -v jenkins_home:/var/jenkins_home \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v /usr/bin/docker:/usr/bin/docker \
  -v ~/devops-series/01-cicd-jenkins-docker:/workspace \
  custom-jenkins:2.452.3
```

Four things to notice in this run command. Port 8080 is the Jenkins UI. Port 50000 is for build agents. The jenkins_home volume persists the Jenkins configuration across container restarts. The Docker socket and binary mounts let Jenkins run Docker commands on the host. And the workspace bind mount gives Jenkins access to our project files at /workspace.

Now wait for it to come up.

```bash
until curl -s http://localhost:8080/login | grep -q "Jenkins"; do
  echo "waiting..."; sleep 5
done
echo "Jenkins is ready"
```

When you see Jenkins is ready, open your browser at localhost:8080. Log in with the credentials you passed in the environment variables."

---

## SEGMENT 6 — STEP 4: PIPELINE AND JOB (14:30 – 18:00)

**[ON SCREEN: Editor showing pipeline.groovy, then terminal running the API calls]**

"Now let's look at the pipeline. This is the heart of the project.

The pipeline has five stages. Let me walk through each one.

Checkout: we use GitSCM to clone the app repo from our bare remote. The `git log -1 --oneline` command gives us traceability — the build log will always show exactly which commit triggered it.

Test: we spin up an ephemeral Python container, mount the app source, install dependencies, and run pytest. The container is destroyed when tests finish. By running tests in a container, we guarantee the test environment is identical on every agent, on every machine. This is how you avoid the 'works on my machine' problem. Notice we publish a JUnit XML report — this creates a test trend graph in Jenkins so you can see if tests are getting flakier over time.

Build: we build the Docker image tagged with the build number. Every build produces a uniquely tagged, immutable artifact. Build 15 will always be build 15. You can roll back to it anytime.

Deploy: we stop and remove the old container, then start the new one. This is a simple blue-replace pattern. In production you would do blue-green or rolling deployment with Kubernetes — we cover that in later projects.

Smoke test: instead of a hardcoded sleep, we resolve the container's IP address and poll the health endpoint in a retry loop. This is more reliable because we are not guessing how long the app takes to start. If the app does not become healthy within 30 seconds, the stage fails and we dump the container logs.

Now let's create the Jenkins job via API — no clicking in the UI.

We use Python to inject the pipeline script into the job XML template. This avoids all the escaping pitfalls you get with sed or awk when the script contains special characters.

Then we fetch the CSRF crumb and POST the XML to the createItem API. If the job already exists, we POST to config.xml instead to update it."

---

## SEGMENT 7 — STEP 5 AND 6: TRIGGER AND DEMO (18:00 – 21:00)

**[ON SCREEN: Browser showing Jenkins UI with pipeline stages, then terminal showing curl responses]**

"Let's trigger the first build.

```bash
curl -s -u admin:ChangeMe123! -H "$CRUMB" \
  -X POST http://localhost:8080/job/flask-cicd/build
```

Switch to your browser. Go to localhost:8080, click on flask-cicd, and watch the pipeline run in real time. You will see each stage light up — checkout, test, build, deploy, smoke test.

When it finishes green, hit the app endpoint.

```bash
curl -s http://localhost:5000/health
```

You should get back status ok with the version number.

Now let's prove the continuous part of CI/CD. We make a code change, commit it, and push it. Jenkins detects the SCM change within two minutes and re-runs the full pipeline automatically.

```bash
cd app
sed -i 's/CI\/CD with Jenkins + Docker/CI\/CD with Jenkins + Docker v2/' app.py
git add app.py
git commit -m "Update homepage message to v2"
git push origin main
```

Wait for the pipeline to complete, then curl the home endpoint.

```bash
curl -s http://localhost:5000/
```

You should see the updated message. That is continuous delivery — one commit, automatic deployment, zero manual steps."

---

## SEGMENT 8 — COMMON MISTAKES AND TROUBLESHOOTING (21:00 – 23:30)

**[ON SCREEN: Terminal showing error messages and fixes]**

"Let me cover the failures I see people hit most often.

**Mistake 1 — Docker permission denied in Jenkins**
You see: 'Got permission denied while trying to connect to the Docker daemon socket'.
Fix: make sure you added the jenkins user to the docker group in the Dockerfile with `usermod -aG docker jenkins`. Also confirm /var/run/docker.sock is mounted. Run `docker exec jenkins ls -la /var/run/docker.sock` to check.

**Mistake 2 — CSRF crumb errors (403 No valid crumb)**
You see this when you call the Jenkins API without fetching a crumb first, or when the crumb expires between calls.
Fix: always fetch a fresh crumb immediately before each API call. Do not cache it across multiple calls.

**Mistake 3 — Smoke test fails with 'host.docker.internal not found'**
This happens on Linux. `host.docker.internal` is a Docker Desktop feature on Mac and Windows — it does not exist on Linux.
Our pipeline fixes this by using `docker inspect` to get the container's actual bridge IP. Never hardcode host.docker.internal in a pipeline meant for Linux.

**Mistake 4 — Jenkins plugins fail to install**
You see plugin download errors during image build. This usually means a version conflict or a network issue.
Fix: run the build again. Plugin downloads are retried. If a specific plugin version is no longer available, check the Jenkins update center for the latest version and update plugins.txt.

**Mistake 5 — Build number tag collision**
If you delete and recreate the Jenkins container without wiping the jenkins_home volume, the build counter resets. You might try to push an image tag that already exists.
Fix: always use a registry with content-addressable storage. Or append a git SHA to the tag: `IMAGE_TAG=${env.BUILD_NUMBER}-${env.GIT_COMMIT[0..6]}`."

---

## SEGMENT 9 — INTERVIEW QUESTIONS (23:30 – 25:30)

**[ON SCREEN: Text overlay with question, then spoken answer]**

"Let me give you the interview answers for the six questions this project covers.

**Declarative vs scripted pipeline**: Declarative is structured, opinionated, and easier to read — use it for standard pipelines. Scripted is Groovy code with full flexibility — use it when you need complex logic that declarative syntax cannot express. In most teams, declarative is the standard.

**Reproducible builds**: Pin all versions — Docker base images, package dependencies, plugin versions. Run tests in ephemeral containers so the host environment is irrelevant. Tag images with build numbers, never use 'latest' in production.

**Tests before image build**: Building and pushing an image takes time and disk space. If tests fail, that work is wasted. More importantly, a failed test means the code is broken — you should never ship broken code in an image. Tests are the quality gate that protects the registry.

**Securing Jenkins credentials**: Never hardcode credentials in Groovy scripts or pipelines. Use Jenkins Credentials Store with credential IDs. In the pipeline, use `withCredentials` binding so secrets are masked in logs. For cloud deployments, use IAM roles or Workload Identity instead of stored secrets at all.

**Deployment and rollback**: Tag images with build numbers so every deployment is traceable. For rollback, `docker run` the previous build number tag. In Kubernetes, this is `kubectl rollout undo`. The key insight is that rollback is only safe if you have immutable, versioned artifacts — which is why the image tagging strategy matters.

**Scaling Jenkins with agents**: Use Jenkins agents on separate hosts or in Docker/Kubernetes. The controller handles scheduling, agents handle execution. Define agent labels so CPU-heavy builds go to large nodes and fast tests go to lighter ones. In Kubernetes, use the Jenkins Kubernetes plugin to spawn on-demand pod agents."

---

## SEGMENT 10 — CLOSING (25:30 – 26:30)

**[ON SCREEN: Final terminal showing green pipeline + app responding. Then slide with next project teaser]**

"Let's recap what we built.

A fully automated CI/CD pipeline that takes a code commit and produces a running, health-checked container — without any manual steps. Every commit is tested before any image is built. Every image is immutably tagged. Every deployment is smoke-tested.

The skills you practised here — pipeline-as-code, containerized CI, Docker multi-stage builds, API-driven Jenkins setup — these come up in every serious DevOps interview.

Add this to your resume: 'Implemented a production-style Jenkins CI/CD pipeline for a Dockerized Python API, automating test, build, deploy, and smoke-test stages and reducing manual release effort by over 80%.'

In the next project, we take this further. Instead of Jenkins polling a Git repo and pushing to a server, we flip the model — the cluster pulls from Git. That is GitOps with ArgoCD, and it is how the largest Kubernetes teams in the world manage deployments. See you there."

---

## PRODUCTION NOTES FOR RECORDING

- Record at 1920x1080, terminal font size 18+
- Keep terminal background dark (Dracula or One Dark theme)
- Zoom in on key commands and output
- Pause 2 seconds after each expected output before moving on
- At Segment 8 (mistakes), have a second terminal pre-staged with the error so you can show it live
- Add chapter markers at each Segment boundary for YouTube
- B-roll suggestion: architecture diagram overlay as SVG animation for Segment 2
