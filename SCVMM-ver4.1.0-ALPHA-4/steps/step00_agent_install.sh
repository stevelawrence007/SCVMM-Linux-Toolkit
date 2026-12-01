
#!/usr/bin/env bash
#
# Step 00 - SCVMM Guest Agent Installation
#

step00_audit() {
    local agent="/opt/microsoft/scvmmguestagent/bin/scvmmguestagent.bin"
    local init="/etc/init.d/scvmmguestagent"

if [[ $EUID -ne 0 ]]; then
    set_step_result FAIL "Root privileges required; launch manager with sudo"
    return
fi

    if [[ ! -f "$agent" ]] || [[ ! -x "$agent" ]]; then
        set_step_result WARN "SCVMM Guest Agent is not installed; installation required"
        return
    fi

    if [[ ! -f "$init" ]] || [[ ! -x "$init" ]]; then
        set_step_result FAIL "SCVMM Guest Agent init script missing or not executable"
        return
    fi

    if ! systemctl is-enabled scvmmguestagent 2>/dev/null | grep -qx enabled; then
        set_step_result FAIL "SCVMM Guest Agent service is not enabled"
        return
    fi

    set_step_result PASS "SCVMM Guest Agent installed and enabled"
}

step00_fix() {
    local installer="$SCVMM_ROOT/agent/install"
    local archive="$SCVMM_ROOT/agent/scvmmguestagent.1.0.4.1032.x64.tar"
    local agent="/opt/microsoft/scvmmguestagent/bin/scvmmguestagent.bin"

    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required; run toolkit with sudo"
        return
    fi

    if [[ ! -x "$installer" ]]; then
        set_step_result FAIL "Microsoft installer missing or not executable"
        return
    fi

    if [[ ! -f "$archive" ]]; then
        set_step_result FAIL "Microsoft agent archive not found"
        return
    fi

    if [[ -e "$agent" ]]; then
        step00_audit
        return
    fi

    printf 'Installing Microsoft SCVMM Guest Agent...\n'

    if ! "$installer" "$archive"; then
        set_step_result FAIL "Microsoft SCVMM Guest Agent installation failed"
        return
    fi

    # Verify against the established Step 02 criteria.
    if [[ ! -f "$agent" ]] || [[ ! -x "$agent" ]]; then
        set_step_result FAIL "Installation failed: agent executable missing"
        return
    fi

    if [[ ! -f /etc/init.d/scvmmguestagent ]] ||
       [[ ! -x /etc/init.d/scvmmguestagent ]]; then
        set_step_result FAIL "Installation failed: init script missing"
        return
    fi

    if ! systemctl is-enabled scvmmguestagent 2>/dev/null | grep -qx enabled; then
        set_step_result FAIL "Installation failed: agent service is not enabled"
        return
    fi

    set_step_result PASS "SCVMM Guest Agent successfully installed and verified"
}

step00_verify() {
    step00_audit
}
