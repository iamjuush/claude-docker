#!/bin/bash
set -e

# Process extensions if config exists
if [[ "$CLAUDE_DOCKER_EXTENSIONS" == "1" && -f /tmp/.claude-docker.yml ]]; then
    echo "📦 Installing project extensions..."

    # Install apt packages (requires sudo since running as non-root)
    apt_pkgs=$(yq -r '.apt // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$apt_pkgs" ]]; then
        sudo apt-get update -qq
        echo "$apt_pkgs" | xargs sudo apt-get install -y -qq
    fi

    # Install npm packages (requires sudo for global install)
    npm_pkgs=$(yq -r '.npm // [] | .[]' /tmp/.claude-docker.yml 2>/dev/null)
    if [[ -n "$npm_pkgs" ]]; then
        echo "$npm_pkgs" | xargs sudo npm install -g --silent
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
