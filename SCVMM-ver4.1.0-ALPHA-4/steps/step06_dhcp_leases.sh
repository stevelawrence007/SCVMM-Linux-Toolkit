
#!/usr/bin/env bash

step06_audit() {
    local n=0 d

    for d in /var/lib/dhclient /var/lib/dhcp /var/lib/NetworkManager; do
        [[ -d "$d" ]] || continue

        n=$((n + $(find "$d" -type f -iname '*lease*' 2>/dev/null | wc -l)))
    done

    if (( n > 0 )); then
        set_step_result WARN "$n DHCP lease files found; cleanup recommended"
    else
        set_step_result PASS "No common DHCP lease files detected; static IP deployment"
    fi
}

step06_fix() {
    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required; run toolkit with sudo"
        return
    fi

    local d
    local removed=0

    for d in /var/lib/dhclient /var/lib/dhcp /var/lib/NetworkManager; do
        [[ -d "$d" ]] || continue

        while IFS= read -r -d '' file; do
            rm -f -- "$file" || {
                set_step_result FAIL "Unable to remove DHCP lease file: $file"
                return
            }
            removed=$((removed + 1))
        done < <(find "$d" -type f -iname '*lease*' -print0 2>/dev/null)
    done

    set_step_result PASS "$removed stale DHCP lease files removed; static network configuration untouched"
}

step06_verify() {
    step06_audit
}
