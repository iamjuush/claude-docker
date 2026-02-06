# Claude Docker Sandbox

Run `claude --dangerously-skip-permissions` safely inside a Docker container. Your project files are mounted in, but Claude's actions are sandboxed from your host system.

## Features

- **Automatic interception**: Shell function intercepts `--dangerously-skip-permissions` and routes to Docker
- **Ephemeral containers**: Each session runs in a fresh container, destroyed after use
- **Full environment passthrough**: Your `~/.claude` config, settings, and plugins work inside the container
- **OAuth credential passthrough**: Extracts OAuth tokens from macOS Keychain so Max/Pro subscriptions work in the container
- **Proxy support**: Automatically rewrites `localhost`/`127.0.0.1` URLs to `host.docker.internal` for proxies (LiteLLM, etc.)
- **Extensible**: Add project-specific dependencies via `.claude-docker.yml` or `Dockerfile.claude`

## Prerequisites

- Docker installed and running
- Claude Code CLI installed on host (for non-sandboxed usage)
- `jq` installed (for settings.json parsing)

## Install

```bash
git clone <repo-url>
cd claude-docker
./install.sh
```

Restart your terminal or run:
```bash
source ~/.zshrc  # or ~/.bashrc
```

## Usage

```bash
cd ~/my-project

# Runs in Docker sandbox automatically
claude --dangerously-skip-permissions "do something risky"

# Runs normally on host (no flag = no sandbox)
claude "help me with this code"
```

## How It Works

1. Shell function intercepts the `claude` command
2. If `--dangerously-skip-permissions` flag is detected, routes to Docker
3. Your current directory mounts at `/workspace`
4. `~/.claude` mounts for authentication, settings, and plugins
5. OAuth credentials are extracted from macOS Keychain and mounted into the container
6. Environment variables from `settings.json` are extracted and passed to container
7. Localhost URLs are rewritten to `host.docker.internal` for proxy compatibility
8. Container is destroyed after each run (ephemeral)

## Configuration

### Using with a Proxy (LiteLLM, etc.)

If your `~/.claude/settings.json` contains localhost URLs (e.g., for LiteLLM):

```json
{
  "env": {
    "ANTHROPIC_BASE_URL": "http://localhost:4000"
  }
}
```

The sandbox automatically rewrites these to `host.docker.internal` so the container can reach services running on your host machine.

### Authentication

The sandbox supports all authentication methods:

- **API key**: Set `ANTHROPIC_API_KEY` in your environment or `settings.json` — works as-is
- **OAuth (Max/Pro subscription)**: On macOS, tokens are automatically extracted from the Keychain and mounted into the container. No manual setup needed.

### Plugin Support

Plugins from `~/.claude/plugins/` are mounted into the container. However:

- **Text-based plugins** (like `superpowers`): Work fully
- **Binary plugins** (like `claude-notifications-go`): May not work if they contain macOS-specific binaries

## Extending the Base Image

### Simple Extensions: .claude-docker.yml

Create `.claude-docker.yml` in your project root for runtime dependencies:

```yaml
apt:
  - postgresql-client
  - redis-tools

npm:
  - typescript
  - eslint

pip:
  - pandas
  - numpy

scripts:
  - echo "Custom setup complete"
```

Packages install at container start.

### Complex Extensions: Dockerfile.claude

For heavier customizations, create `Dockerfile.claude` in your project root:

```dockerfile
FROM claude-sandbox:latest

# Install Java
RUN apt-get update && apt-get install -y openjdk-17-jdk

# Install Scala
RUN curl -fL https://github.com/coursier/coursier/releases/latest/download/cs-x86_64-pc-linux.gz | gunzip > /usr/local/bin/cs \
    && chmod +x /usr/local/bin/cs \
    && cs setup --yes

# Add more customizations...
```

This image is built once per project (based on directory hash) and cached.

See `examples/` for more extension examples.

## Included Tools

The base image includes:

- **Node.js 20** + npm
- **Python 3.11** + pip
- **Go** (Ubuntu package)
- **Rust** + Cargo (Ubuntu package)
- **Ruby**
- Common utilities: git, curl, wget, jq, yq, build-essential

## Uninstall

```bash
./uninstall.sh
```

This removes the Docker image. You'll also need to manually remove the `claude()` function from your `~/.zshrc` or `~/.bashrc`:

```bash
# Look for and remove the section starting with:
# claude-docker-sandbox
```

## Troubleshooting

### "Cannot connect to proxy/API"

If using a local proxy, ensure:
1. The proxy is running on your host machine
2. Your `settings.json` uses `localhost`, `127.0.0.1`, or `0.0.0.0` (auto-rewritten)

### "Plugin not found" errors

Binary plugins compiled for macOS won't work in the Linux container. Text-based plugins should work fine.

### "Not logged in" or authentication prompt in container

If using a Max/Pro subscription (OAuth), ensure you're logged in on the host first (`claude /login`). The sandbox extracts tokens from the macOS Keychain at launch. If the Keychain is locked or credentials are missing, the container won't have auth tokens.

### Container can't write to mounted directory

The container runs as user `claude` (UID 1000). If your project files have restrictive permissions, you may need to adjust them.

## License

MIT
