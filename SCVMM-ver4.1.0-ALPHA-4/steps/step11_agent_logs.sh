
#!/usr/bin/env bash

step11_audit() {
    local logdir="/var/opt/microsoft/scvmmguestagent/log"
    local count

    if [[ ! -d "$logdir" ]]; then
        set_step_result WARN "SCVMM guest agent log directory not found"
        return
    fi

    count=$(find "$logdir" -type f -size +0c 2>/dev/null | wc -l)

    if (( count > 0 )); then
        set_step_result WARN "$count SCVMM guest agent log files contain data"
    else
        set_step_result PASS "SCVMM guest agent log directory empty"
    fi
}

step11_fix() {
    local logdir="/var/opt/microsoft/scvmmguestagent/log"

    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required to clear agent logs"
        return
    fi

    if [[ ! -d "$logdir" ]]; then
        set_step_result WARN "SCVMM guest agent log directory not found; nothing to clear"
        return
    fi

    if ! find "$logdir" -type f -delete; then
        set_step_result FAIL "Unable to clear SCVMM guest agent logs"
        return
    fi

    step11_verify
}

step11_verify() {
    step11_audit
}
