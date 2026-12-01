#!/usr/bin/env bash

set -uo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

echo "SCVMM Linux Template Preparation Manager"
echo "Version: 4.1.0-ALPHA"
echo

# Help is read-only and does not require root.
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    bash "$DIR/manager.sh" "$@"
    exit $?
fi

if [[ "$EUID" -ne 0 ]]; then
    echo "Please run using sudo:"
    echo "sudo bash \"$DIR/launch.sh\""
    exit 2
fi

echo "Starting manager..."
echo

bash "$DIR/manager.sh" "$@"
RESULT=$?

echo
echo "Manager exited with status: $RESULT"

exit "$RESULT"
