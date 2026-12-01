
#!/usr/bin/env bash
#
# Core engine
# SCVMM Linux Template Preparation Manager v4
#
# Step 00       Agent installation gate
# Steps 01-13  Template preparation
# Step 14       Final certification
#

scvmm_init_paths() {
    if [[ -z "$STATE_ROOT" ]]; then
        if (( EUID == 0 )); then
            STATE_ROOT=/var/lib/scvmm-template
        else
            STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/scvmm-template"
        fi
    fi

    if [[ -z "$LOG_ROOT" ]]; then
        if (( EUID == 0 )); then
            LOG_ROOT=/var/log/scvmm-template
        else
            LOG_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/scvmm-template/log"
        fi
    fi

    MODULE_ROOT="${MODULE_ROOT:-$SCVMM_ROOT/steps}"
    STATE_FILE="$STATE_ROOT/steps.tsv"
    ACTIVITY_LOG="$LOG_ROOT/activity.log"

    mkdir -p -- "$STATE_ROOT" "$LOG_ROOT" || {
        printf 'ERROR: Cannot create state/log directories.\n' >&2
        return 1
    }

    touch -- "$STATE_FILE" "$ACTIVITY_LOG" || {
        printf 'ERROR: Cannot initialize state/log files.\n' >&2
        return 1
    }

    chmod 700 "$STATE_ROOT" "$LOG_ROOT" 2>/dev/null || true
}

scvmm_log() {
    local event="$1"
    local detail="${2:-}"
    local now

    now="$(date -Is 2>/dev/null || date)"
    detail="${detail//$'\t'/ }"
    detail="${detail//$'\n'/ }"

    printf '%s\t%s\t%s\n' "$now" "$event" "$detail" >> "$ACTIVITY_LOG"
}

set_step_result() {
    STEP_STATUS="${1:-WARN}"
    STEP_MESSAGE="${2:-No detail supplied}"

    case "$STEP_STATUS" in
        PASS|WARN|FAIL) ;;
        *)
            STEP_STATUS=FAIL
            STEP_MESSAGE='Invalid step status returned by module'
            ;;
    esac
}

step_name() {
    case "$1" in
        0) printf '%s' 'SCVMM Agent Installation';;
        1) printf '%s' 'Base OS / kernel / Hyper-V integration';;
        2) printf '%s' 'SCVMM guest agent';;
        3) printf '%s' 'cloud-init / specialization';;
        4) printf '%s' 'SSH host identity';;
        5) printf '%s' 'Machine ID / D-Bus identity';;
        6) printf '%s' 'DHCP lease state';;
        7) printf '%s' 'NIC / network identity';;
        8) printf '%s' 'Subscription identity';;
        9) printf '%s' 'fstab UUID / LABEL references';;
        10) printf '%s' 'Logs and command history';;
        11) printf '%s' 'SCVMM agent logs';;
        12) printf '%s' 'Disk reclamation';;
        13) printf '%s' 'Shutdown readiness';;
        14) printf '%s' 'Final certification';;
        *) printf 'Unknown step %s' "$1";;
    esac
}

scvmm_clean_field() {
    local v="$1"

    v="${v//$'\t'/ }"
    v="${v//$'\n'/ }"
    v="${v//$'\r'/ }"

    printf '%s' "$v"
}

record_result() {
    local id="$1"
    local status="$2"
    local message="$3"
    local stamp tmp

    stamp="$(date -Is 2>/dev/null || date)"
    message="$(scvmm_clean_field "$message")"

    tmp="$(mktemp "$STATE_ROOT/.state.XXXXXX")" || return 1

    awk -F '\t' -v id="$id" '$1 != id' "$STATE_FILE" > "$tmp" || {
        rm -f "$tmp"
        return 1
    }

    printf '%s\t%s\t%s\t%s\n' \
        "$id" "$status" "$stamp" "$message" >> "$tmp"

    chmod 600 "$tmp" 2>/dev/null || true

    mv -f -- "$tmp" "$STATE_FILE" || return 1

    scvmm_log "STEP_$id" "$status: $message"
}

get_status() {
    awk -F '\t' -v id="$1" \
        '$1==id {s=$2} END {print s==""?"NOT RUN":s}' \
        "$STATE_FILE"
}

get_message() {
    awk -F '\t' -v id="$1" \
        '$1==id {m=$4} END {print m}' \
        "$STATE_FILE"
}

get_timestamp() {
    awk -F '\t' -v id="$1" \
        '$1==id {t=$3} END {print t}' \
        "$STATE_FILE"
}

scvmm_invalidate_certification() {
    local status

    status="$(get_status 14)"

    if [[ "$status" != "NOT RUN" ]]; then
        record_result 14 WARN \
            'Certification invalidated because a preparation check was rerun or changed'
    fi
}

# --------------------------------------------------
# LOAD STEP MODULES
# --------------------------------------------------

scvmm_load_modules() {
    local i action fn
    local -a matches

    # Step 00 is mandatory.
    if [[ ! -f "$MODULE_ROOT/step00_agent_install.sh" ]]; then
        printf 'ERROR: Missing Step 00 agent installation module\n' >&2
        return 1
    fi

    source "$MODULE_ROOT/step00_agent_install.sh" || return 1

    for action in audit fix verify; do
        fn="step00_${action}"

        declare -F "$fn" >/dev/null || {
            printf 'ERROR: Step 00 does not define %s\n' "$fn" >&2
            return 1
        }
    done

    # Load preparation Steps 01-13.
    for i in $(seq -w 1 "$STEP_COUNT"); do
        matches=( "$MODULE_ROOT/step${i}_"*.sh )

        if (( ${#matches[@]} != 1 )) || [[ ! -f "${matches[0]}" ]]; then
            printf 'ERROR: Missing or ambiguous module for step %s in %s\n' \
                "$i" "$MODULE_ROOT" >&2
            return 1
        fi

        source "${matches[0]}" || return 1

        for action in audit fix verify; do
            fn="step${i}_${action}"

            declare -F "$fn" >/dev/null || {
                printf 'ERROR: %s does not define %s\n' \
                    "${matches[0]}" "$fn" >&2
                return 1
            }
        done
    done

    # Step 14 certification module.
    if [[ ! -f "$MODULE_ROOT/step14_certification.sh" ]]; then
        printf 'ERROR: Missing Step 14 certification module\n' >&2
        return 1
    fi

    source "$MODULE_ROOT/step14_certification.sh" || return 1

    declare -F step14_certify >/dev/null || {
        printf 'ERROR: Step 14 must define step14_certify\n' >&2
        return 1
    }
}

# --------------------------------------------------
# EXECUTE INDIVIDUAL STEPS
# --------------------------------------------------

run_step() {
    local id="$1"
    local action="${2:-audit}"
    local fn

    [[ "$id" =~ ^(0|[1-9]|1[0-3])$ ]] || {
        printf 'Invalid preparation step: %s\n' "$id" >&2
        return 2
    }

    case "$action" in
        audit|fix|verify) ;;
        *)
            printf 'Invalid action: %s\n' "$action" >&2
            return 2
            ;;
    esac

    fn="step$(printf '%02d' "$id")_${action}"

    declare -F "$fn" >/dev/null || {
        printf 'ERROR: Module does not implement %s\n' "$fn" >&2
        return 1
    }

    scvmm_invalidate_certification

    STEP_STATUS=UNKNOWN
    STEP_MESSAGE=''

    if ! "$fn"; then
        set_step_result FAIL "$action handler exited with an error"
    fi

    [[ "$STEP_STATUS" != UNKNOWN ]] || \
        set_step_result FAIL "$action handler did not return a result"

    record_result "$id" "$STEP_STATUS" "$STEP_MESSAGE" || return 1

    printf '%02d  %-7s  %s\n' \
        "$id" "$STEP_STATUS" "$STEP_MESSAGE"
}

# --------------------------------------------------
# AUDIT / FIX / VERIFY WORKFLOW
# --------------------------------------------------

run_step_workflow() {
    local id="$1"

    run_step "$id" audit || return 1

    if [[ "$(get_status "$id")" != PASS ]]; then
        run_step "$id" fix || return 1
    fi

    run_step "$id" verify || return 1

    [[ "$(get_status "$id")" == PASS ]]
}

# --------------------------------------------------
# AUDIT ALL PREPARATION CHECKS
# --------------------------------------------------

audit_all() {
    local id rc=0

    # Agent installation gate first.
    run_step 0 audit || rc=1

    # Do not run preparation checks if agent gate fails.
    if [[ "$(get_status 0)" != PASS ]]; then
        printf '\nBLOCKED: Step 00 must PASS before preparation audits.\n'
        return 1
    fi

    for id in $(seq 1 "$STEP_COUNT"); do
        run_step "$id" audit || rc=1
    done

    return "$rc"
}


# --------------------------------------------------
# AUTOMATIC REMEDIATION CLASSIFICATION
# --------------------------------------------------

scvmm_step_fixable() {
    case "$1" in
        3|4|5|6|10|11) return 0 ;;
        *) return 1 ;;
    esac
}

# --------------------------------------------------
# ISSUE REPORT
# --------------------------------------------------

show_issue_report() {
    local id status message
    local fixable=0 manual=0

    printf '\nSCVMM PREPARATION AUDIT RESULTS\n\n'

    for id in $(seq 1 "$STEP_COUNT"); do
        status="$(get_status "$id")"

        [[ "$status" == PASS || "$status" == "NOT RUN" ]] && continue

        message="$(get_message "$id")"

        printf 'STEP %02d  %-7s %s\n' "$id" "$status" "$(step_name "$id")"
        printf '         %s\n' "$message"

        if scvmm_step_fixable "$id"; then
            printf '         FIXABLE - automatic repair available\n'
            ((fixable+=1))
        else
            printf '         MANUAL REVIEW REQUIRED\n'
            ((manual+=1))
        fi

        printf '\n'
    done

    printf 'AUTOMATIC REPAIRS AVAILABLE: %d\n' "$fixable"
    printf 'MANUAL REVIEW REQUIRED:      %d\n' "$manual"

    if [[ "$(get_status 0)" != PASS ]]; then
        printf '\nINSTALLATION GATE BLOCKED: Step 00 must PASS.\n'
    fi

    printf '\n'
}

# --------------------------------------------------
# FIX ISSUES AND RE-AUDIT
# --------------------------------------------------

fix_issues() {
    local id status attempted=0

    if [[ "$(get_status 0)" != PASS ]]; then
        printf '\nBLOCKED: Install the SCVMM Guest Agent using Step 00 first.\n'
        return 1
    fi

    printf '\n'
    show_issue_report

    for id in $(seq 1 "$STEP_COUNT"); do
        status="$(get_status "$id")"

        [[ "$status" == PASS || "$status" == "NOT RUN" ]] && continue

        if scvmm_step_fixable "$id"; then
            ((attempted+=1))
        fi
    done

    if (( attempted == 0 )); then
        printf 'No eligible automatic repairs found.\n'
        return 0
    fi

    confirm_action "Run $attempted automatic repairs? Template identity and cleanup data may be modified." || {
        printf 'Automatic remediation cancelled.\n'
        return 1
    }

    printf '\n============================================\n'
    printf 'SCVMM AUTOMATIC REMEDIATION STARTED\n'
    printf '============================================\n'

    for id in $(seq 1 "$STEP_COUNT"); do
        status="$(get_status "$id")"

        [[ "$status" == PASS || "$status" == "NOT RUN" ]] && continue

        scvmm_step_fixable "$id" || continue

        printf '\n--- STEP %02d: %s ---\n' "$id" "$(step_name "$id")"

        # Execute repair, then independently verify.
        run_step "$id" fix || true
        run_step "$id" verify || true
    done

    printf '\n============================================\n'
    printf 'RE-RUNNING COMPLETE PREPARATION AUDIT\n'
    printf '============================================\n\n'

    audit_all || true

    show_issue_report

    printf '\nAUTOMATIC REMEDIATION FINISHED\n'
    printf 'Review remaining issues before certification.\n\n'

    return 0
}

# --------------------------------------------------
# FINAL CERTIFICATION
# --------------------------------------------------

certify_all() {
    audit_all || {
        printf '\nCertification cannot proceed: preparation audit incomplete.\n'
        return 1
    }

    STEP_STATUS=UNKNOWN
    STEP_MESSAGE=''

    step14_certify || {
        [[ "$STEP_STATUS" == UNKNOWN ]] && \
            set_step_result FAIL 'Certification handler failed'
    }

    [[ "$STEP_STATUS" != UNKNOWN ]] || \
        set_step_result FAIL 'Certification handler did not return a result'

    [[ "$STEP_STATUS" == PASS ]]
}

# --------------------------------------------------
# DASHBOARD COLORS
# --------------------------------------------------

scvmm_color_status() {
    local status="$1"
    local color=''
    local reset=''

    if [[ -t 1 && "${NO_COLOR:-}" == '' ]]; then
        reset=$'\033[0m'

        case "$status" in
            PASS) color=$'\033[32m';;
            WARN) color=$'\033[33m';;
            FAIL) color=$'\033[31m';;
            *) color=$'\033[90m';;
        esac
    fi

    printf '%s%s%s' "$color" "$status" "$reset"
}

# --------------------------------------------------
# DASHBOARD
# --------------------------------------------------

show_dashboard() {
    local i status message stamp
    local pass=0 warn=0 fail=0 pending=0
    local os_name host kernel arch virt ip uptime_text
    local agent_status readiness readiness_color
    local width=194

    os_name="$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-unknown}")"
    host="$(hostname 2>/dev/null || printf unknown)"
    kernel="$(uname -r 2>/dev/null || printf unknown)"
    arch="$(uname -m 2>/dev/null || printf unknown)"
    virt="$(systemd-detect-virt 2>/dev/null || printf unknown)"
    ip="$(hostname -I 2>/dev/null || printf unavailable)"
    uptime_text="$(uptime -p 2>/dev/null || printf unknown)"

    printf '\n'
    printf '%s\n' '=============================================================================================================='
    printf '  %s  v%s\n' "$TOOL_NAME" "$TOOL_VERSION"
    printf '%s\n' '=============================================================================================================='
    printf '  VM HOST: %-28s  VIRTUALIZATION: %-16s  ARCHITECTURE: %s\n' "$host" "$virt" "$arch"
    printf '  OPERATING SYSTEM: %s\n' "$os_name"
    printf '  KERNEL: %-28s  IP ADDRESS: %-35s  UPTIME: %s\n' "$kernel" "${ip:-unavailable}" "$uptime_text"
    printf '%s\n' '--------------------------------------------------------------------------------------------------------------'

    agent_status="$(get_status 0)"

printf '  SCVMM AGENT STATUS: '

if [[ "$agent_status" == PASS ]]; then
    printf '\033[1;32mPASS - INSTALLED AND ENABLED\033[0m\n'
else
    printf '\033[1;33mWARN - NEEDS INSTALLATION (STEP 00)\033[0m\n'
fi

    printf '%s\n' '--------------------------------------------------------------------------------------------------------------'
    printf '  TEMPLATE PREPARATION STATUS\n'
    printf '%s\n' '--------------------------------------------------------------------------------------------------------------'
    printf '  %-4s %-7s %-39s %-19s %s\n' \
        'STEP' 'STATUS' 'CHECK' 'LAST RUN' 'DETAIL'
    printf '%s\n' '--------------------------------------------------------------------------------------------------------------'

    for i in $(seq 0 14); do
        status="$(get_status "$i")"
        message="$(get_message "$i")"
        stamp="$(get_timestamp "$i")"

        if (( i < 14 )); then
            case "$status" in
                PASS) ((pass+=1));;
                WARN) ((warn+=1));;
                FAIL) ((fail+=1));;
                *) ((pending+=1));;
            esac
        fi

        [[ -n "$message" ]] || message='Not audited yet'
        [[ -n "$stamp" ]] || stamp='--'

        message="${message//$'\n'/ }"
        message="${message//$'\r'/ }"

        printf '  %02d   ' "$i"
        scvmm_color_status "$status"
        printf ' %-39.39s %-19s %.112s\n' \
            "$(step_name "$i")" \
            "${stamp:0:19}" \
            "$message"
    done

    printf '%s\n' '--------------------------------------------------------------------------------------------------------------'
    printf '  TOTAL PREPARATION CHECKS: %s PASS | %s WARN | %s FAIL | %s NOT RUN\n' \
        "$pass" "$warn" "$fail" "$pending"

    status="$(get_status 14)"

    if (( fail > 0 )); then
        readiness='NOT READY - BLOCKING ISSUES FOUND'
        readiness_color=FAIL
    elif (( warn > 0 || pending > 0 )); then
        readiness='NOT CERTIFIED - REVIEW OR COMPLETE CHECKS'
        readiness_color=WARN
    elif [[ "$status" == PASS ]]; then
        readiness='CERTIFIED - ALL GUEST CHECKS PASSED'
        readiness_color=PASS
    else
        readiness='READY FOR CERTIFICATION - RUN OPERATION 1'
        readiness_color=WARN
    fi

    printf '\n'
    printf '%s\n' '=============================================================================================================='
    printf '  TEMPLATE READINESS: '
    scvmm_color_status "$readiness_color"
    printf '   %s\n' "$readiness"
    printf '%s\n' '=============================================================================================================='
    printf '\n'
}
# --------------------------------------------------
# OPERATOR CONFIRMATION
# --------------------------------------------------

confirm_action() {
    local prompt="$1"
    local answer

    [[ "${SCVMM_ASSUME_YES:-0}" == 1 ]] && return 0

    [[ -t 0 ]] || {
        printf 'Confirmation required: %s\n' "$prompt" >&2
        return 1
    }

    read -r -p "$prompt [y/N]: " answer

    [[ "${answer,,}" == y || "${answer,,}" == yes ]]
}

# --------------------------------------------------
# RESET SAVED STATE
# --------------------------------------------------

reset_state() {
    local target="${1:-all}"
    local tmp

    if [[ "$target" == all ]]; then
        tmp="$(mktemp "$STATE_ROOT/.reset.XXXXXX")" || return 1

        : > "$tmp"
        mv -f -- "$tmp" "$STATE_FILE"
    else
        [[ "$target" =~ ^(0|[1-9]|1[0-4])$ ]] || {
            printf 'Reset target must be 0-14 or all\n' >&2
            return 2
        }

        tmp="$(mktemp "$STATE_ROOT/.reset.XXXXXX")" || return 1

        awk -F '\t' -v id="$target" \
            '$1 != id && !(id != 14 && $1 == 14)' \
            "$STATE_FILE" > "$tmp" || {
                rm -f "$tmp"
                return 1
            }

        mv -f -- "$tmp" "$STATE_FILE"
    fi

    scvmm_log RESET "$target"

    printf 'State reset: %s\n' "$target"
}
