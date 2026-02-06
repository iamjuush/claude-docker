#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "🐳 Building claude-sandbox Docker image..."
docker build -t claude-sandbox "$SCRIPT_DIR"

SHELL_RC="$HOME/.zshrc"
[[ -f "$HOME/.bashrc" && ! -f "$HOME/.zshrc" ]] && SHELL_RC="$HOME/.bashrc"

# Remove existing function if present (for upgrades)
if grep -q "# claude-docker-sandbox" "$SHELL_RC"; then
    echo "🔄 Updating existing shell function..."
    # Remove old function block (from marker to closing brace)
    sed -i.bak '/^# claude-docker-sandbox$/,/^}$/d' "$SHELL_RC"
    rm -f "${SHELL_RC}.bak"
fi

# Add function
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

        # Create modified plugin config files with host paths rewritten to container paths
        local tmp_plugins=""
        local tmp_marketplaces=""
        if [[ -f "$HOME/.claude/plugins/installed_plugins.json" ]]; then
            tmp_plugins=$(mktemp)
            sed "s|$HOME/.claude|/home/claude/.claude|g" \
                "$HOME/.claude/plugins/installed_plugins.json" > "$tmp_plugins"
        fi
        if [[ -f "$HOME/.claude/plugins/known_marketplaces.json" ]]; then
            tmp_marketplaces=$(mktemp)
            sed "s|$HOME/.claude|/home/claude/.claude|g" \
                "$HOME/.claude/plugins/known_marketplaces.json" > "$tmp_marketplaces"
        fi

        local cmd=(docker run --rm -it
            --add-host host.docker.internal:host-gateway
            -v "$(pwd):/workspace"
            -v "$HOME/.claude:/home/claude/.claude"
            -v "$HOME/.claude.json:/home/claude/.claude.json"
        )

        # Mount modified plugin config files with rewritten paths
        if [[ -n "$tmp_plugins" ]]; then
            cmd+=(-v "$tmp_plugins:/home/claude/.claude/plugins/installed_plugins.json:ro")
        fi
        if [[ -n "$tmp_marketplaces" ]]; then
            cmd+=(-v "$tmp_marketplaces:/home/claude/.claude/plugins/known_marketplaces.json:ro")
        fi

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

        # Extract OAuth credentials from macOS Keychain for container auth
        # (macOS Keychain isn't accessible inside Linux containers)
        local tmp_creds=""
        local keychain_creds
        keychain_creds=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null || true)
        if [[ -n "$keychain_creds" ]]; then
            tmp_creds=$(mktemp)
            if [[ -f "$HOME/.claude/.credentials.json" ]]; then
                jq -s '(.[0] // {}) * (.[1] // {})' "$HOME/.claude/.credentials.json" <(echo "$keychain_creds") > "$tmp_creds"
            else
                echo "$keychain_creds" > "$tmp_creds"
            fi
            cmd+=(-v "$tmp_creds:/home/claude/.claude/.credentials.json:ro")
        fi

        if [[ -f ".claude-docker.yml" ]]; then
            cmd+=(-v "$(pwd)/.claude-docker.yml:/tmp/.claude-docker.yml")
            cmd+=(-e "CLAUDE_DOCKER_EXTENSIONS=1")
        fi

        cmd+=("$image" "$@")
        "${cmd[@]}"
        local exit_code=$?

        # Cleanup temp files
        [[ -n "$tmp_settings" && -f "$tmp_settings" ]] && rm -f "$tmp_settings"
        [[ -n "$tmp_plugins" && -f "$tmp_plugins" ]] && rm -f "$tmp_plugins"
        [[ -n "$tmp_marketplaces" && -f "$tmp_marketplaces" ]] && rm -f "$tmp_marketplaces"
        [[ -n "$tmp_creds" && -f "$tmp_creds" ]] && rm -f "$tmp_creds"

        return $exit_code
    else
        command claude "$@"
    fi
}
EOF
echo "✅ Shell function installed to $SHELL_RC"

echo ""
echo "✅ Done! Restart your shell or run: source $SHELL_RC"
