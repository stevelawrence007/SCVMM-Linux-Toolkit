
#!/usr/bin/env bash

step13_audit() {
    if pgrep -af '[a]pt|[d]pkg|[d]nf|[y]um|[z]ypper|[p]ackagekit' >/dev/null 2>&1; then
        set_step_result FAIL "Package management activity detected; wait before shutdown"
        return
    fi

    if [[ -e /var/run/reboot-required ]]; then
        set_step_result WARN "Pending reboot detected; resolve before final shutdown"
        return
    fi

    set_step_result PASS "No active package operations or pending reboot; ready for operator shutdown"
}

step13_fix() {
    set_step_result WARN "No automatic action; shutdown remains an operator decision"
}

step13_verify() {
    step13_audit
}
