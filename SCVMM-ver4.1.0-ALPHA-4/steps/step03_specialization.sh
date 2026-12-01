
#!/usr/bin/env bash

step03_audit() {
    if ! command -v cloud-init >/dev/null 2>&1; then
        set_step_result PASS "cloud-init absent"
        return
    fi

    local enabled
    enabled=$(systemctl is-enabled \
        cloud-init.service \
        cloud-init-local.service \
        cloud-config.service \
        cloud-final.service 2>/dev/null || true)

    if grep -qx 'enabled' <<< "$enabled"; then
        set_step_result FAIL "cloud-init units enabled; first-boot ownership conflict possible"
        return
    fi

    set_step_result PASS "cloud-init installed but disabled; SCVMM owns first-boot specialization"
}

step03_fix() {
    if ! command -v cloud-init >/dev/null 2>&1; then
        set_step_result PASS "cloud-init absent; no remediation required"
        return
    fi

    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required; run toolkit with sudo"
        return
    fi

    local units=(
        cloud-init.service
        cloud-init-local.service
        cloud-config.service
        cloud-final.service
    )

    if ! systemctl disable "${units[@]}"; then
        set_step_result FAIL "Unable to disable cloud-init services"
        return
    fi

    # Verify actual enabled state
    for unit in "${units[@]}"; do
        local state
        state=$(systemctl is-enabled "$unit" 2>/dev/null || true)

        case "$state" in
            enabled)
                set_step_result FAIL "Cloud-init unit still enabled: $unit"
                return
                ;;
        esac
    done

    set_step_result PASS "Cloud-init services disabled; package retained; SCVMM owns first-boot specialization"
}

step03_verify() {
    step03_audit
}
