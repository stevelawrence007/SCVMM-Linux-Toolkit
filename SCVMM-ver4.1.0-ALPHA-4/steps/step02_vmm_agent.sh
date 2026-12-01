
#!/usr/bin/env bash

step02_audit() {
    local agent="/opt/microsoft/scvmmguestagent/bin/scvmmguestagent.bin"
    local init="/etc/init.d/scvmmguestagent"

    # Check agent binary
    if [[ ! -f "$agent" ]] || [[ ! -x "$agent" ]]; then
        set_step_result FAIL "SCVMM guest agent binary missing or not executable"
        return
    fi

    # Check init script
    if [[ ! -f "$init" ]] || [[ ! -x "$init" ]]; then
        set_step_result FAIL "SCVMM guest agent init script missing or not executable"
        return
    fi

    # Check service enabled at boot
    if ! systemctl is-enabled scvmmguestagent 2>/dev/null | grep -qx "enabled"; then
        set_step_result FAIL "SCVMM guest agent service is not enabled"
        return
    fi

    set_step_result PASS "SCVMM guest agent installed and enabled; ISO specialization deferred until deployment"
}

step02_fix() {
    set_step_result WARN "No automatic remediation; Microsoft agent installation requires explicit review"
}

step02_verify() {
    step02_audit
}
