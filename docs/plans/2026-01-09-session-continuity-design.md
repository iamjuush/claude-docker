# Session Continuity: Mount .claude.json

## Problem

When running Claude in the Docker sandbox, users are repeatedly prompted for:
- Dark theme preference
- Subscription/OAuth login

This happens because `~/.claude.json` (which stores global state like auth tokens and preferences) is not mounted into the container.

## Solution

Mount `~/.claude.json` read-write into the container alongside the existing `~/.claude/` mount.

Note: Read-only mount was attempted first but Claude Code requires write access to this file (updates startup counts, tips history, etc.).

### Change Required

In `install.sh`, add this line to the docker run command (after line 64):

```bash
-v "$HOME/.claude.json:/home/claude/.claude.json"
```

### What This Fixes

- OAuth tokens persist (no re-authentication prompts)
- Theme preference persists (no dark mode prompts)
- Onboarding flags carry over
- Full bidirectional sync of global state

## Implementation

Single line addition to `install.sh` in the `cmd` array construction.
