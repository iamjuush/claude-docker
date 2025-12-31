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