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
        local project_hash=$(echo "$(pwd)" | shasum | cut -c1-8)

        if [[ -f "Dockerfile.claude" ]]; then
            image="claude-sandbox-${project_hash}"
            if ! docker image inspect "$image" &>/dev/null; then
                echo "🔨 Building project-specific image..."
                docker build -t "$image" -f Dockerfile.claude .
            fi
        fi

        echo "🐳 Running Claude in Docker sandbox..."

        # Rewrite localhost/loopback addresses to host.docker.internal for proxy URLs
        local base_url="${ANTHROPIC_BASE_URL:-}"
        if [[ -n "$base_url" ]]; then
            base_url="${base_url//localhost/host.docker.internal}"
            base_url="${base_url//127.0.0.1/host.docker.internal}"
            base_url="${base_url//0.0.0.0/host.docker.internal}"
        fi

        local cmd=(docker run --rm -it
            --add-host host.docker.internal:host-gateway
            -v "$(pwd):/workspace"
            -v "$HOME/.claude:/home/claude/.claude"
            -e ANTHROPIC_API_KEY
            -e CLAUDE_API_KEY
        )

        # Pass through proxy URL if set
        if [[ -n "$base_url" ]]; then
            cmd+=(-e "ANTHROPIC_BASE_URL=$base_url")
        fi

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
