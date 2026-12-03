#!/usr/bin/env bash
# Hands the plugin's sensitive cert_password option to ldh as LDH_CERT_PASSWORD in every Bash command
# of the session. Claude Code exports the option to hook processes only, and sources CLAUDE_ENV_FILE
# before each Bash command.

if [ -n "${CLAUDE_PLUGIN_OPTION_CERT_PASSWORD:-}" ] && [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    printf 'export LDH_CERT_PASSWORD=%q\n' "$CLAUDE_PLUGIN_OPTION_CERT_PASSWORD" >> "$CLAUDE_ENV_FILE"
fi
