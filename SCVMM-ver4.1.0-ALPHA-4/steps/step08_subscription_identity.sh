
#!/usr/bin/env bash

step08_audit() {
    if ! command -v pro >/dev/null 2>&1; then
        set_step_result PASS "Ubuntu Pro client absent; no subscription identity"
        return
    fi

    local status

    status=$(pro status 2>&1)

    if grep -q "This machine is not attached to an Ubuntu Pro subscription" <<< "$status"; then
        set_step_result PASS "Ubuntu Pro installed but not attached; no subscription identity to clone"
        return
    fi

    if grep -q "This machine is attached to an Ubuntu Pro subscription" <<< "$status"; then
        set_step_result WARN "Ubuntu Pro subscription attached; review before template cloning"
        return
    fi

    set_step_result WARN "Unable to determine Ubuntu Pro attachment status; manual review required"
}

step08_fix() {
    set_step_result WARN "No automatic subscription changes; Ubuntu Pro attachment must be reviewed explicitly"
}

step08_verify() {
    step08_audit
}
