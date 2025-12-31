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

        # Create modified settings.json with localhost rewritten to host.docker.internal
        local tmp_settings=""
        if [[ -f "$HOME/.claude/settings.json" ]]; then
            tmp_settings=$(mktemp)
            sed -e 's/localhost/host.docker.internal/g' \
                -e 's/127\.0\.0\.1/host.docker.internal/g' \
                -e 's/0\.0\.0\.0/host.docker.internal/g' \
                "$HOME/.claude/settings.json" > "$tmp_settings"
        fi

        local cmd=(docker run --rm -it
            --add-host host.docker.internal:host-gateway
            -v "$(pwd):/workspace"
            -v "$HOME/.claude:/home/claude/.claude"
        )

        # Mount modified settings.json over the original
        if [[ -n "$tmp_settings" ]]; then
            cmd+=(-v "$tmp_settings:/home/claude/.claude/settings.json:ro")

            # Extract env vars from settings.json and pass as -e flags
            # This ensures Claude Code sees them as actual environment variables
            while IFS='=' read -r key value; do
                # Rewrite localhost URLs
                value="${value//localhost/host.docker.internal}"
                value="${value//127.0.0.1/host.docker.internal}"
                value="${value//0.0.0.0/host.docker.internal}"
                cmd+=(-e "$key=$value")
            done < <(jq -r '.env // {} | to_entries[] | "\(.key)=\(.value)"' "$HOME/.claude/settings.json" 2>/dev/null)
        fi

        if [[ -f ".claude-docker.yml" ]]; then
            cmd+=(-v "$(pwd)/.claude-docker.yml:/tmp/.claude-docker.yml")
            cmd+=(-e "CLAUDE_DOCKER_EXTENSIONS=1")
        fi

        cmd+=("$image" "$@")
        "${cmd[@]}"
        local exit_code=$?

        # Cleanup temp settings file
        [[ -n "$tmp_settings" && -f "$tmp_settings" ]] && rm -f "$tmp_settings"

        return $exit_code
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
