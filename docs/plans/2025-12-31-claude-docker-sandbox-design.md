# Claude Docker Sandbox Design

Run `claude --dangerously-skip-permissions` inside a Docker container for isolation. Your project files are mounted in, but Claude's actions are sandboxed from your host system.

## Components

1. **Dockerfile** — Lean base image with common dev tools
2. **entrypoint.sh** — Processes extensions before launching Claude
3. **Shell function** — Intercepts `claude --dangerously-skip-permissions` and redirects to Docker
4. **install.sh** — Builds image and installs shell function
5. **uninstall.sh** — Removes image and provides cleanup instructions

## Project Structure

```
claude-docker/
├── Dockerfile
├── entrypoint.sh
├── install.sh
├── uninstall.sh
├── README.md
├── examples/
│   ├── Dockerfile.claude.spark    # Example: Scala/Spark setup
│   └── .claude-docker.yml         # Example: Simple extensions
└── docs/
    └── plans/
        └── 2025-12-31-claude-docker-sandbox-design.md
```

## Dockerfile

```dockerfile
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Base tools
RUN apt-get update && apt-get install -y \
    curl wget git jq unzip zip build-essential \
    ca-certificates gnupg lsb-release

# Node.js 20 LTS
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs

# Python 3.11 + pip
RUN apt-get install -y python3.11 python3-pip python3.11-venv \
    && ln -sf /usr/bin/python3.11 /usr/bin/python

# Go 1.22
RUN wget -q https://go.dev/dl/go1.22.0.linux-amd64.tar.gz \
    && tar -C /usr/local -xzf go1.22.0.linux-amd64.tar.gz \
    && rm go1.22.0.linux-amd64.tar.gz
ENV PATH=$PATH:/usr/local/go/bin

# Rust
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
ENV PATH=$PATH:/root/.cargo/bin

# Ruby
RUN apt-get install -y ruby-full

# yq for YAML parsing
RUN wget -q https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 -O /usr/local/bin/yq \
    && chmod +x /usr/local/bin/yq

# Claude Code CLI
RUN npm install -g @anthropic-ai/claude-code

# Entrypoint
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/entrypoint.sh"]
```

## entrypoint.sh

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

## Shell Function

Added to `~/.zshrc` or `~/.bashrc`:

```bash
# claude-docker-sandbox
claude() {
    local use_docker=false
    for arg in "$@"; do
        [[ "$arg" == "--dangerously-skip-permissions" ]] && use_docker=true && break
    done

    if [[ "$use_docker" == true ]]; then
        local image="claude-sandbox"
        local project_hash=$(echo "$(pwd)" | md5sum | cut -c1-8)

        # Check for Dockerfile.claude (complex extension)
        if [[ -f "Dockerfile.claude" ]]; then
            image="claude-sandbox-${project_hash}"
            if ! docker image inspect "$image" &>/dev/null; then
                echo "🔨 Building project-specific image..."
                docker build -t "$image" -f Dockerfile.claude .
            fi
        fi

        echo "🐳 Running Claude in Docker sandbox..."

        # Build docker run command
        local cmd=(docker run --rm -it
            -v "$(pwd):/workspace"
            -v "$HOME/.claude:/root/.claude"
            -e ANTHROPIC_API_KEY
            -e CLAUDE_API_KEY
        )

        # Check for .claude-docker.yml (simple extension)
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
```

## install.sh

```bash
#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "Building claude-sandbox Docker image..."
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
    echo "Shell function added to $SHELL_RC"
else
    echo "Shell function already installed"
fi

echo ""
echo "Done! Restart your shell or run: source $SHELL_RC"
```

## uninstall.sh

```bash
#!/bin/bash

echo "Removing claude-sandbox image..."
docker rmi claude-sandbox 2>/dev/null || true

# Remove project-specific images
docker images --format '{{.Repository}}' | grep '^claude-sandbox-' | xargs -r docker rmi 2>/dev/null || true

echo ""
echo "Remove the claude() function from your shell config manually."
echo "Look for '# claude-docker-sandbox' in ~/.zshrc or ~/.bashrc"
echo "and delete from that line through the closing brace."
```

## Extensibility

### Simple Extensions: .claude-docker.yml

Create in your project root for lightweight additions:

```yaml
apt:
  - postgresql-client
  - redis-tools

npm:
  - typescript
  - ts-node

pip:
  - pandas
  - pyspark

scripts:
  - curl -sSL https://some-installer.sh | bash
```

Packages are installed at container start. Fast for small additions but runs every time.

### Complex Extensions: Dockerfile.claude

Create in your project root for heavy customizations:

```dockerfile
FROM claude-sandbox:latest

# Java 17
RUN apt-get update && apt-get install -y openjdk-17-jdk
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

# Scala 2.12
RUN curl -fL https://github.com/coursier/coursier/releases/latest/download/cs-x86_64-pc-linux.gz | gzip -d > /usr/local/bin/cs \
    && chmod +x /usr/local/bin/cs \
    && cs setup --yes --apps scala:2.12.18,scalac:2.12.18

# Gradle 8
RUN wget -q https://services.gradle.org/distributions/gradle-8.5-bin.zip \
    && unzip -q gradle-8.5-bin.zip -d /opt \
    && ln -s /opt/gradle-8.5/bin/gradle /usr/local/bin/gradle \
    && rm gradle-8.5-bin.zip

# Spark 3.5
RUN wget -q https://dlcdn.apache.org/spark/spark-3.5.0/spark-3.5.0-bin-hadoop3-scala2.12.tgz \
    && tar -xzf spark-3.5.0-bin-hadoop3-scala2.12.tgz -C /opt \
    && ln -s /opt/spark-3.5.0-bin-hadoop3-scala2.12 /opt/spark \
    && rm spark-3.5.0-bin-hadoop3-scala2.12.tgz
ENV SPARK_HOME=/opt/spark
ENV PATH=$SPARK_HOME/bin:$PATH
```

Built once per project and cached. Better for heavy dependencies.

**Priority:** If both exist, `Dockerfile.claude` wins.

## Usage

```bash
# Install
git clone https://github.com/YOUR_USERNAME/claude-docker.git
cd claude-docker
./install.sh
source ~/.zshrc

# Use
cd ~/my-project
claude --dangerously-skip-permissions   # Runs in Docker
claude                                    # Runs normally on host
```

## Container Behavior

- **Lifecycle:** Ephemeral — destroyed after each run
- **Network:** Full access (can install packages, hit APIs)
- **Auth:** Mounts `~/.claude` and passes `ANTHROPIC_API_KEY` / `CLAUDE_API_KEY`
- **Workspace:** Current directory mounted at `/workspace`
