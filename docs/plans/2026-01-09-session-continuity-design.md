# Session Continuity: Mount .claude.json

## Problem

When running Claude in the Docker sandbox, users are repeatedly prompted for:
- Dark theme preference
- Subscription/OAuth login

This happens because `~/.claude.json` (which stores global state like auth tokens and preferences) is not mounted into the container.

## Solution

Mount `~/.claude.json` read-only into the container alongside the existing `~/.claude/` mount.

### Change Required

In `install.sh`, add this line to the docker run command (after line 64):

```bash
-v "$HOME/.claude.json:/home/claude/.claude.json:ro"
```

### What This Fixes

- OAuth tokens persist (no re-authentication prompts)
- Theme preference persists (no dark mode prompts)
- Onboarding flags carry over

### Limitations (Read-Only)

Changes made inside the container won't persist back to host:
- Theme changes
- New MCP server configurations
- Other global state modifications

Users who want bidirectional sync can change `:ro` to `:rw`.

## Implementation

Single line addition to `install.sh` in the `cmd` array construction.
