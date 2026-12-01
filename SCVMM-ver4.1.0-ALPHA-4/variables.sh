
#!/usr/bin/env bash
#
# SCVMM Linux Template Preparation Manager
# Version 4.1.0-Alpha
#

TOOL_NAME="SCVMM Linux Template Preparation Manager"
TOOL_VERSION="4.1.0-ALPHA"

# Step definitions
AGENT_STEP=0
FIRST_PREP_STEP=1
LAST_PREP_STEP=13
CERTIFICATION_STEP=14

# Number of preparation checks (excluding installation and certification)
STEP_COUNT=13

# Total steps including installation and certification
TOTAL_STEP_COUNT=15

# Dashboard refresh interval
REFRESH_SECONDS="${SCVMM_REFRESH_SECONDS:-30}"

# Application directories
SCVMM_ROOT="${SCVMM_ROOT:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)}"

MODULE_ROOT="${SCVMM_MODULE_ROOT:-$SCVMM_ROOT/steps}"

# State and logging locations
STATE_ROOT="${SCVMM_STATE_ROOT:-}"
LOG_ROOT="${SCVMM_LOG_ROOT:-}"

# Agent installation files
AGENT_INSTALLER="$SCVMM_ROOT/agent/install"
AGENT_ARCHIVE="$SCVMM_ROOT/agent/scvmmguestagent.1.0.4.1032.x64.tar"

# Certification requirements
REQUIRE_ALL_PASS=1
REQUIRE_AGENT_INSTALLED=1

# Shutdown behavior
ALLOW_AUTOMATIC_SHUTDOWN=0
REQUIRE_SHUTDOWN_CONFIRMATION=1
