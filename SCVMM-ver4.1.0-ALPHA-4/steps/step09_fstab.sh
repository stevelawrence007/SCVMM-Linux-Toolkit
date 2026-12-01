
#!/usr/bin/env bash

step09_audit() {
    local bad=0
    local line source mountpoint

    while read -r source mountpoint _; do
        [[ -z "$source" || "$source" == \#* ]] && continue

        # Reject unstable physical disk device references.
        if [[ "$source" =~ ^/dev/(sd[a-z]|vd[a-z]|xvd[a-z]|nvme[0-9]) ]]; then
            echo "Unstable disk reference: $source"
            bad=1
        fi

        # Report filesystem sources that are not stable identifiers
        # or recognized virtual/special filesystems.
        if [[ "$source" == /dev/* ]]; then
            echo "Review device reference: $source"
        fi

    done < /etc/fstab

    if (( bad )); then
        set_step_result FAIL "fstab contains unstable disk device references"
        return
    fi

    set_step_result PASS "No unstable physical disk references detected in fstab"
}

step09_fix() {
    set_step_result WARN "No automatic fstab changes; disk references require explicit review"
}

step09_verify() {
    step09_audit
}
