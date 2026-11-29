#!/usr/bin/env bash
# =============================================================================
# tlmgr-verify.sh — report which tracked TeX Live packages are actually present
#
# tlmgr-packages.txt is the *desired* state. This script records the *actual*
# state of the machine it runs on, because TeX Live is a rolling distribution
# and a failed tlmgr install is otherwise invisible after the fact.
#
# Output (git-ignored):
#   state/tlmgr-status-<host>-<date>.txt     desired vs. installed, with versions
#   state/tlmgr-installed-<host>-<date>.txt  full snapshot of everything installed
#
# Usage:
#   ./scripts/tlmgr-verify.sh           # table on stdout, report in state/
#   ./scripts/tlmgr-verify.sh --quiet   # only the report paths
#
# Exit code: 0 if every tracked package is installed, 1 otherwise.
# =============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGES_FILE="$SCRIPT_DIR/tlmgr-packages.txt"
STATE_DIR="$SCRIPT_DIR/state"
QUIET=false
[ "${1:-}" = "--quiet" ] && QUIET=true

find_tlmgr() {
    if [ -n "${TLMGR:-}" ]; then
        printf '%s\n' "$TLMGR"
        return 0
    fi
    if command -v tlmgr >/dev/null 2>&1; then
        command -v tlmgr
        return 0
    fi
    local cand
    for cand in "${CONDA_PREFIX:-/nonexistent}"/texlive/bin/*/tlmgr \
                "$HOME"/.conda/envs/*/texlive/bin/*/tlmgr; do
        [ -x "$cand" ] && { printf '%s\n' "$cand"; return 0; }
    done
    return 1
}

if ! TLMGR="$(find_tlmgr)"; then
    echo "Error: tlmgr not found. Activate the latex-env Conda environment." >&2
    exit 2
fi
if [ ! -f "$PACKAGES_FILE" ]; then
    echo "Error: $PACKAGES_FILE not found." >&2
    exit 2
fi

mapfile -t PACKAGES < <(grep -v '^\s*#' "$PACKAGES_FILE" | grep -v '^\s*$' | sed 's/:\+$//')
if [ ${#PACKAGES[@]} -eq 0 ]; then
    echo "No packages listed in $PACKAGES_FILE."
    exit 0
fi

HOST="$(uname -n)"
TODAY="$(date +%F)"
TL_VERSION="$("$TLMGR" --version 2>/dev/null | awk -F'version ' '/TeX Live/{print $2}')"
TL_REVISION="$("$TLMGR" --version 2>/dev/null | awk -F'revision ' '/revision/{print $2}')"
TL_ROOT="$("$TLMGR" --version 2>/dev/null | awk -F'installation: ' '/installation:/{print $2}')"
TL_REPO="$("$TLMGR" option repository 2>/dev/null | awk -F'): ' '{print $2}')"

# One call for all packages: "name,version,installed"
declare -A VERSION INSTALLED
while IFS=, read -r name version installed; do
    [ -z "$name" ] && continue
    VERSION["$name"]="$version"
    INSTALLED["$name"]="$installed"
done < <("$TLMGR" info --data name,cat-version,installed "${PACKAGES[@]}" 2>/dev/null)

mkdir -p "$STATE_DIR"
STATUS_REPORT="$STATE_DIR/tlmgr-status-$HOST-$TODAY.txt"
SNAPSHOT_REPORT="$STATE_DIR/tlmgr-installed-$HOST-$TODAY.txt"

header() {
    echo "host:        $HOST"
    echo "date:        $(date '+%F %T')"
    echo "tex live:    ${TL_VERSION:-?} (tlmgr revision ${TL_REVISION:-?})"
    echo "tex root:    ${TL_ROOT:-?}"
    echo "repository:  ${TL_REPO:-?}"
    echo "packages:    $PACKAGES_FILE (${#PACKAGES[@]} entries)"
}

missing=()
{
    header
    echo ""
    printf '%-4s %-28s %s\n' "ST" "PACKAGE" "VERSION"
    for pkg in "${PACKAGES[@]}"; do
        if [ "${INSTALLED[$pkg]:-0}" = "1" ]; then
            printf '%-4s %-28s %s\n' "ok" "$pkg" "${VERSION[$pkg]:-?}"
        else
            printf '%-4s %-28s %s\n' "MISS" "$pkg" "-"
            missing+=("$pkg")
        fi
    done
    echo ""
    echo "missing: ${#missing[@]} of ${#PACKAGES[@]}"
} > "$STATUS_REPORT"

"$TLMGR" info --only-installed --data name,cat-version 2>/dev/null > "$SNAPSHOT_REPORT"

if [ "$QUIET" = true ]; then
    echo "$STATUS_REPORT"
    echo "$SNAPSHOT_REPORT"
else
    cat "$STATUS_REPORT"
    echo ""
    echo "report:   $STATUS_REPORT"
    echo "snapshot: $SNAPSHOT_REPORT ($(wc -l < "$SNAPSHOT_REPORT") packages installed in total)"
fi

if [ ${#missing[@]} -gt 0 ]; then
    [ "$QUIET" = true ] || { echo ""; printf 'Missing: %s\n' "${missing[*]}" >&2; }
    exit 1
fi
