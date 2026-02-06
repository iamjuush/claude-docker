# Auto-Login for Sandbox Mode

## Problem

When running Claude Code in the Docker sandbox with a Max subscription (OAuth-based auth), the container cannot authenticate because:

1. OAuth tokens are stored in the **macOS Keychain** (service: `Claude Code-credentials`), not in files
2. The file-based fallback (`~/.claude/.credentials.json`) only contains MCP OAuth tokens, not the Claude auth tokens
3. The container (Linux) has no access to the host's macOS Keychain
4. Claude Code prompts for interactive login (`/login`), which blocks headless/loop usage

## Solution

At container launch, extract the full credential JSON from the macOS Keychain, merge it with the existing file-based credentials (to preserve MCP tokens), and mount the merged file into the container at `~/.claude/.credentials.json`.

The container's Claude Code reads `.credentials.json` as its fallback storage (no Keychain available on Linux), finds the `claudeAiOauth` block with access + refresh tokens, and authenticates without any interactive prompt.

## Implementation

### Changes to `install.sh`

Add credential extraction between the existing settings.json handling and the docker run command assembly:

```bash
# Extract OAuth credentials from macOS Keychain and merge with file-based creds
local tmp_creds=""
local keychain_creds
keychain_creds=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null)
if [[ -n "$keychain_creds" ]]; then
    tmp_creds=$(mktemp)
    if [[ -f "$HOME/.claude/.credentials.json" ]]; then
        jq -s '.[0] * .[1]' "$HOME/.claude/.credentials.json" <(echo "$keychain_creds") > "$tmp_creds"
    else
        echo "$keychain_creds" > "$tmp_creds"
    fi
    cmd+=(-v "$tmp_creds:/home/claude/.claude/.credentials.json")
fi
```

Cleanup added to the existing temp file cleanup block:

```bash
[[ -n "$tmp_creds" && -f "$tmp_creds" ]] && rm -f "$tmp_creds"
```

### How token refresh works

Since the merged credentials file includes both `accessToken` and `refreshToken`, Claude Code can refresh expired tokens non-interactively. The `.credentials.json` mount is read-only (inherited from the parent `~/.claude` mount), but this is acceptable because:
- Token refresh happens in-memory during the session
- Each container launch gets fresh tokens extracted from the Keychain
- The host's Keychain remains the source of truth

### Compatibility

- **macOS only**: The `security` command is macOS-specific. On Linux hosts, credentials are already file-based, so this problem doesn't exist.
- **No Keychain available**: If the Keychain extraction fails (no credentials, locked keychain), the function silently continues without injecting credentials - same behavior as today.
- **API key users**: Unaffected. `ANTHROPIC_API_KEY` takes precedence over file-based credentials.
