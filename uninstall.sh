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
