#!/usr/bin/env bash
# Localization gate — see scripts/l10n-check.py. Soren suite `l10n`.
set -euo pipefail
exec python3 "$(cd "$(dirname "$0")" && pwd)/l10n-check.py" "$@"
