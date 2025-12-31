# Claude Docker Sandbox Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Create a shell alias that intercepts `claude --dangerously-skip-permissions` and runs Claude Code inside a Docker container for isolation.

**Architecture:** A Docker image with common dev tools + Claude CLI, an entrypoint script that processes optional project extensions, and a shell function that detects the dangerous flag and redirects to Docker.

**Tech Stack:** Docker, Bash, Ubuntu 22.04 base image, yq for YAML parsing

---

## Task 1: Create Base Dockerfile

**Files:**
- Create: `Dockerfile`

**Step 1: Create the Dockerfile**

```dockerfile
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Base tools
RUN apt-get update && apt-get install -y \
    curl wget git jq unzip zip build-essential \
    ca-certificates gnupg lsb-release \
    && rm -rf /var/lib/apt/lists/*

# Node.js 20 LTS
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Python 3.11 + pip
RUN apt-get update && apt-get install -y \
    python3.11 python3-pip python3.11-venv \
    && ln -sf /usr/bin/python3.11 /usr/bin/python \
    && rm -rf /var/lib/apt/lists/*

# Go 1.22
RUN wget -q https://go.dev/dl/go1.22.0.linux-amd64.tar.gz \
    && tar -C /usr/local -xzf go1.22.0.linux-amd64.tar.gz \
    && rm go1.22.0.linux-amd64.tar.gz
ENV PATH=$PATH:/usr/local/go/bin

# Rust
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
ENV PATH=$PATH:/root/.cargo/bin

# Ruby
RUN apt-get update && apt-get install -y ruby-full \
    && rm -rf /var/lib/apt/lists/*

# yq for YAML parsing
RUN wget -q https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 -O /usr/local/bin/yq \
    && chmod +x /usr/local/bin/yq

# Claude Code CLI
RUN npm install -g @anthropic-ai/claude-code

WORKDIR /workspace
```

**Step 2: Commit**

```bash
git add Dockerfile
git commit -m "feat: add base Dockerfile with dev tools"
```

---

## Task 2: Create Entrypoint Script

**Files:**
- Create: `entrypoint.sh`

**Step 1: Create the entrypoint script**

```bash
#!/bin/bash
set -e

# Process extensions if config exists
if [[ "$CLAUDE_DOCKER_EXTENSIONS" == "1" && -f /tmp/.claude-docker.yml ]]; then
    echo "📦 Installing project extensions..."

    # Install apt packages
    apt_pkgs=$(yq -r '.apt // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$apt_pkgs" ]]; then
        apt-get update -qq
        echo "$apt_pkgs" | xargs apt-get install -y -qq
    fi

    # Install npm packages
    npm_pkgs=$(yq -r '.npm // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$npm_pkgs" ]]; then
        echo "$npm_pkgs" | xargs npm install -g --silent
    fi

    # Install pip packages
    pip_pkgs=$(yq -r '.pip // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$pip_pkgs" ]]; then
        echo "$pip_pkgs" | xargs pip install -q
    fi

    # Run custom scripts
    scripts=$(yq -r '.scripts // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$scripts" ]]; then
        echo "$scripts" | while read -r script; do
            eval "$script"
        done
    fi
fi

# Launch Claude with all passed arguments
exec claude "$@"
```

**Step 2: Commit**

```bash
git add entrypoint.sh
git commit -m "feat: add entrypoint script with extension support"
```

---

## Task 3: Update Dockerfile with Entrypoint

**Files:**
- Modify: `Dockerfile`

**Step 1: Add entrypoint to Dockerfile**

Append to end of Dockerfile:

```dockerfile
# Entrypoint
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
```

**Step 2: Commit**

```bash
git add Dockerfile
git commit -m "feat: add entrypoint to Dockerfile"
```

---

## Task 4: Create Install Script

**Files:**
- Create: `install.sh`

**Step 1: Create the install script**

```bash
#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "🐳 Building claude-sandbox Docker image..."
docker build -t claude-sandbox "$SCRIPT_DIR"

SHELL_RC="$HOME/.zshrc"
[[ -f "$HOME/.bashrc" && ! -f "$HOME/.zshrc" ]] && SHELL_RC="$HOME/.bashrc"

# Add function if not already present
if ! grep -q "# claude-docker-sandbox" "$SHELL_RC"; then
    echo "" >> "$SHELL_RC"
    cat >> "$SHELL_RC" << 'EOF'
# claude-docker-sandbox
claude() {
    local use_docker=false
    for arg in "$@"; do
        [[ "$arg" == "--dangerously-skip-permissions" ]] && use_docker=true && break
    done

    if [[ "$use_docker" == true ]]; then
        local image="claude-sandbox"
        local project_hash=$(echo "$(pwd)" | md5sum | cut -c1-8)

        if [[ -f "Dockerfile.claude" ]]; then
            image="claude-sandbox-${project_hash}"
            if ! docker image inspect "$image" &>/dev/null; then
                echo "🔨 Building project-specific image..."
                docker build -t "$image" -f Dockerfile.claude .
            fi
        fi

        echo "🐳 Running Claude in Docker sandbox..."

        local cmd=(docker run --rm -it
            -v "$(pwd):/workspace"
            -v "$HOME/.claude:/root/.claude"
            -e ANTHROPIC_API_KEY
            -e CLAUDE_API_KEY
        )

        if [[ -f ".claude-docker.yml" ]]; then
            cmd+=(-v "$(pwd)/.claude-docker.yml:/tmp/.claude-docker.yml")
            cmd+=(-e "CLAUDE_DOCKER_EXTENSIONS=1")
        fi

        cmd+=("$image" "$@")
        "${cmd[@]}"
    else
        command claude "$@"
    fi
}
EOF
    echo "✅ Shell function added to $SHELL_RC"
else
    echo "ℹ️  Shell function already installed"
fi

echo ""
echo "✅ Done! Restart your shell or run: source $SHELL_RC"
```

**Step 2: Make executable and commit**

```bash
chmod +x install.sh
git add install.sh
git commit -m "feat: add install script"
```

---

## Task 5: Create Uninstall Script

**Files:**
- Create: `uninstall.sh`

**Step 1: Create the uninstall script**

```bash
#!/bin/bash

echo "🗑️  Removing claude-sandbox image..."
docker rmi claude-sandbox 2>/dev/null || true

# Remove project-specific images
docker images --format '{{.Repository}}' | grep '^claude-sandbox-' | xargs -r docker rmi 2>/dev/null || true

echo ""
echo "📝 To complete uninstallation, remove the claude() function from your shell config:"
echo "   1. Open ~/.zshrc or ~/.bashrc"
echo "   2. Find the line: # claude-docker-sandbox"
echo "   3. Delete from that line through the closing brace }"
echo ""
echo "✅ Docker cleanup complete"
```

**Step 2: Make executable and commit**

```bash
chmod +x uninstall.sh
git add uninstall.sh
git commit -m "feat: add uninstall script"
```

---

## Task 6: Create Example Extension Files

**Files:**
- Create: `examples/.claude-docker.yml`
- Create: `examples/Dockerfile.claude.spark`

**Step 1: Create example .claude-docker.yml**

```yaml
# Example: Simple extensions via .claude-docker.yml
# Copy this to your project root and customize

apt:
  - postgresql-client
  - redis-tools

npm:
  - typescript
  - ts-node

pip:
  - pandas
  - requests
```

**Step 2: Create example Dockerfile.claude.spark**

```dockerfile
# Example: Scala/Spark development environment
# Copy to your project root as Dockerfile.claude

FROM claude-sandbox:latest

# Java 17
RUN apt-get update && apt-get install -y openjdk-17-jdk \
    && rm -rf /var/lib/apt/lists/*
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

# Scala 2.12 via Coursier
RUN curl -fL https://github.com/coursier/coursier/releases/latest/download/cs-x86_64-pc-linux.gz | gzip -d > /usr/local/bin/cs \
    && chmod +x /usr/local/bin/cs \
    && cs setup --yes --apps scala:2.12.18,scalac:2.12.18 \
    && rm -rf /root/.cache/coursier

# Gradle 8
RUN wget -q https://services.gradle.org/distributions/gradle-8.5-bin.zip \
    && unzip -q gradle-8.5-bin.zip -d /opt \
    && ln -s /opt/gradle-8.5/bin/gradle /usr/local/bin/gradle \
    && rm gradle-8.5-bin.zip

# Spark 3.5 with Scala 2.12
RUN wget -q https://dlcdn.apache.org/spark/spark-3.5.0/spark-3.5.0-bin-hadoop3-scala2.12.tgz \
    && tar -xzf spark-3.5.0-bin-hadoop3-scala2.12.tgz -C /opt \
    && ln -s /opt/spark-3.5.0-bin-hadoop3-scala2.12 /opt/spark \
    && rm spark-3.5.0-bin-hadoop3-scala2.12.tgz
ENV SPARK_HOME=/opt/spark
ENV PATH=$SPARK_HOME/bin:$PATH
```

**Step 3: Commit**

```bash
mkdir -p examples
git add examples/
git commit -m "docs: add example extension files"
```

---

## Task 7: Create README

**Files:**
- Create: `README.md`

**Step 1: Create the README**

```markdown
# Claude Docker Sandbox

Run `claude --dangerously-skip-permissions` safely inside a Docker container. Your project files are mounted in, but Claude's actions are sandboxed from your host system.

## Prerequisites

- Docker installed and running
- Claude Code CLI installed on host (for non-sandboxed usage)

## Install

```bash
git clone https://github.com/YOUR_USERNAME/claude-docker.git
cd claude-docker
./install.sh
```

Restart your terminal or run `source ~/.zshrc`

## Usage

```bash
cd ~/my-project

# Runs in Docker sandbox
claude --dangerously-skip-permissions

# Runs normally on host
claude
```

## Extending the Base Image

### Simple Extensions: .claude-docker.yml

Create `.claude-docker.yml` in your project root:

```yaml
apt:
  - postgresql-client

npm:
  - typescript

pip:
  - pandas
```

Packages install at container start.

### Complex Extensions: Dockerfile.claude

Create `Dockerfile.claude` in your project root:

```dockerfile
FROM claude-sandbox:latest

RUN apt-get update && apt-get install -y openjdk-17-jdk
# ... more customizations
```

Built once per project and cached.

See `examples/` for more extension examples.

## Uninstall

```bash
./uninstall.sh
```

Then manually remove the `claude()` function from your shell config.

## How It Works

1. Shell function intercepts `claude` command
2. If `--dangerously-skip-permissions` flag detected, runs in Docker
3. Your current directory mounts at `/workspace`
4. `~/.claude` mounts for auth and settings
5. Container is destroyed after each run (ephemeral)
```

**Step 2: Commit**

```bash
git add README.md
git commit -m "docs: add README with usage instructions"
```

---

## Task 8: Create .gitignore

**Files:**
- Create: `.gitignore`

**Step 1: Create .gitignore**

```
# OS
.DS_Store

# IDE
.idea/
.vscode/
*.swp

# Docker build cache
.docker/
```

**Step 2: Commit**

```bash
git add .gitignore
git commit -m "chore: add .gitignore"
```

---

## Task 9: Test the Build

**Step 1: Build the Docker image**

Run:
```bash
docker build -t claude-sandbox .
```

Expected: Build completes successfully (may take 5-10 minutes first time)

**Step 2: Verify image exists**

Run:
```bash
docker images | grep claude-sandbox
```

Expected: Shows `claude-sandbox` image with size ~2-3GB

**Step 3: Test entrypoint help**

Run:
```bash
docker run --rm claude-sandbox --help
```

Expected: Claude CLI help output

---

## Task 10: Test Install Script

**Step 1: Run install script**

Run:
```bash
./install.sh
```

Expected:
- Image builds (or uses cache)
- Shell function added to ~/.zshrc

**Step 2: Source shell config**

Run:
```bash
source ~/.zshrc
```

**Step 3: Verify function exists**

Run:
```bash
type claude
```

Expected: Shows `claude is a shell function`

---

## Summary

After completing all tasks, you will have:

- `Dockerfile` - Base image with dev tools + Claude CLI
- `entrypoint.sh` - Extension processor
- `install.sh` - One-command setup
- `uninstall.sh` - Clean removal
- `examples/` - Extension templates
- `README.md` - Documentation for colleagues
- `.gitignore` - Clean repo

Total: 10 tasks, ~8 commits
