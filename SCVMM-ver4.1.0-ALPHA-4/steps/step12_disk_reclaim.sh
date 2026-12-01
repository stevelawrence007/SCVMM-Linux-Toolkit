
#!/usr/bin/env bash

step12_audit() {
    if ! command -v fstrim >/dev/null 2>&1; then
        set_step_result WARN "fstrim unavailable; install util-linux or evaluate filesystem-specific reclaim"
        return
    fi

    if ! findmnt -rn -t ext4,xfs,btrfs -o TARGET | grep -q .; then
        set_step_result WARN "No supported mounted filesystem detected for fstrim"
        return
    fi

    set_step_result PASS "fstrim available; mounted filesystem reclamation can be attempted"
}

step12_fix() {
    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required for disk reclamation"
        return
    fi

    if ! command -v fstrim >/dev/null 2>&1; then
        set_step_result FAIL "fstrim command not found"
        return
    fi

    local output
    local rc

    output=$(fstrim -av 2>&1)
    rc=$?

    echo "$output"

    if (( rc != 0 )); then
        set_step_result WARN "fstrim returned errors; inspect filesystem and storage support"
        return
    fi

    if grep -qiE 'the discard operation is not supported|operation not supported' <<< "$output"; then
        set_step_result WARN "Some filesystems do not support discard; inspect fstrim output"
        return
    fi

    set_step_result PASS "Filesystem discard operation completed; see fstrim output for reclaimed space"
}

step12_verify() {
    step12_audit
}
