
#!/usr/bin/env bash

step14_certify() {
    local step status bad=0
    local failed=()

    echo
    echo "=============================================="
    echo "       SCVMM TEMPLATE CERTIFICATION"
    echo "=============================================="

    for step in $(seq 0 13); do
        status="$(get_status "$step" 2>/dev/null)"

        printf "Step %02d: %s\n" "$step" "$status"

        if [[ "$status" != PASS ]]; then
            ((bad+=1))
            failed+=("$step")
        fi
    done

    echo
    echo "=============================================="

    if (( bad > 0 )); then
        echo "CERTIFICATION: WITHHELD"
        echo "Outstanding steps: ${failed[*]}"

        set_step_result FAIL \
            "Certification withheld: $bad of 14 preparation checks are not PASS"
    else
        echo "CERTIFICATION: PASS"
        echo
        echo "All 14 preparation checks passed."
        echo "Guest is ready for final template shutdown."
        echo
        echo "External validation remains:"
        echo "  - SCVMM library import"
        echo "  - Two independent clone deployment"
        echo "  - MAC, DHCP and hostname uniqueness"

        set_step_result PASS \
            "All Steps 00-13 passed; VM ready for authorized template shutdown"
    fi

    record_result 14 "$STEP_STATUS" "$STEP_MESSAGE"
    printf '\n14 %-7s %s\n' "$STEP_STATUS" "$STEP_MESSAGE"
}

step14_audit() {
    step14_certify
}

step14_fix() {
    set_step_result WARN \
        "Certification cannot repair preparation checks; resolve outstanding steps"
}

step14_verify() {
    step14_certify
}
