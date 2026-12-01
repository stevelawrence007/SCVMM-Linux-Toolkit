
#!/usr/bin/env bash

# SCVMM Template Preparation Manager
# Step 10 - Logs and command history
#
# Policy:
# - Clear historical login databases.
# - Clear historical shell histories on a best-effort basis.
# - Clean selected historical installation/package logs.
# - Vacuum archived systemd journals.
# - Preserve active journals and operational/security logs.
# - Use scoped systemd-tmpfiles cleanup.
# - Ignore active runtime files and application activity.log.
# - Support repeated execution before and after reboot.

step10_audit() {
    local issues=0
    local f
    local old_boots=""

    # 1. Historical login records.
    for f in /var/log/wtmp /var/log/btmp /var/log/lastlog; do
        if [[ -s "$f" ]]; then
            echo "Historical login data remains: $f"
            ((issues+=1))
        fi
    done

    # 2. Archived previous-boot journals.
    if [[ -d /var/log/journal ]]; then
        if ! command -v journalctl >/dev/null 2>&1; then
            echo "journalctl unavailable"
            ((issues+=1))
        elif ! journalctl \
                --directory=/var/log/journal \
                --list-boots --no-pager >/dev/null 2>&1; then
            echo "Unable to inspect persistent journals"
            ((issues+=1))
        else
            old_boots="$(
                journalctl \
                    --directory=/var/log/journal \
                    --list-boots --no-pager 2>/dev/null |
                    awk '$1 ~ /^-/ {print $1}'
            )"

            if [[ -n "$old_boots" ]]; then
                echo "Previous-boot journal history remains"
                ((issues+=1))
            fi
        fi
    fi

    # Deliberately excluded:
    # - Active system journal
    # - Active OS and security logs
    # - /tmp and /var/tmp runtime contents
    # - Active shell histories
    # - SCVMM activity.log
    # - SCVMM agent operational logs

    if (( issues > 0 )); then
        set_step_result WARN \
            "$issues historical cleanup requirements remain"
    else
        set_step_result PASS \
            "Historical login records and archived journals clean; active OS logging preserved"
    fi
}

step10_fix() {
    local f
    local failures=0

    local historical_logs=(
        /var/log/apt/history.log
        /var/log/apt/term.log
        /var/log/dpkg.log
        /var/log/cloud-init.log
        /var/log/cloud-init-output.log
        /var/log/bootstrap.log
        /var/log/alternatives.log
        /var/log/ubuntu-advantage.log
        /var/log/installer/curtin-install.log
        /var/log/installer/cloud-init.log
        /var/log/installer/cloud-init-output.log
    )

    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL \
            "Root privileges required for historical cleanup"
        return
    fi

    echo "Step 10: Starting historical log and history cleanup"

    # 1. Clear historical login databases.
    for f in /var/log/wtmp /var/log/btmp /var/log/lastlog; do
        if [[ -f "$f" ]]; then
            if truncate -s 0 -- "$f"; then
                echo "CLEANED: $f"
            else
                echo "FAILED: $f"
                ((failures+=1))
            fi
        fi
    done

    # 2. Clear historical shell histories.
    # Best effort: active shells can recreate these files.
    while IFS= read -r -d '' f; do
        if truncate -s 0 -- "$f"; then
            echo "CLEANED: $f"
        else
            echo "FAILED: $f"
            ((failures+=1))
        fi
    done < <(
        find /root /home -maxdepth 2 -type f \
            \( -name '.bash_history' \
            -o -name '.zsh_history' \
            -o -name '.sh_history' \
            -o -name '.history' \) \
            -print0 2>/dev/null
    )

    # 3. Clean selected historical OS installation/package logs.
    # Active authentication, kernel and security logs are preserved.
    for f in "${historical_logs[@]}"; do
        if [[ -f "$f" ]]; then
            if truncate -s 0 -- "$f"; then
                echo "CLEANED: $f"
            else
                echo "FAILED: $f"
                ((failures+=1))
            fi
        fi
    done

    # 4. Rotate and vacuum archived persistent journals.
    if [[ -d /var/log/journal ]]; then
        if ! command -v journalctl >/dev/null 2>&1; then
            echo "FAILED: journalctl unavailable"
            ((failures+=1))
        else
            if ! journalctl --rotate >/dev/null 2>&1; then
                echo "FAILED: journal rotation"
                ((failures+=1))
            elif ! journalctl --vacuum-time=1s >/dev/null 2>&1; then
                echo "FAILED: archived journal vacuum"
                ((failures+=1))
            else
                echo "CLEANED: archived systemd journal history"
            fi
        fi
    fi

    # 5. OS-managed temporary cleanup.
    # Only process /tmp and /var/tmp rules.
    if command -v systemd-tmpfiles >/dev/null 2>&1; then
        if systemd-tmpfiles --clean \
                --prefix=/tmp \
                --prefix=/var/tmp; then
            echo "CLEANED: OS-managed temporary files"
        else
            echo "FAILED: systemd-tmpfiles cleanup"
            ((failures+=1))
        fi
    else
        echo "FAILED: systemd-tmpfiles unavailable"
        ((failures+=1))
    fi

    # 6. Report result.
    if (( failures > 0 )); then
        set_step_result FAIL \
            "$failures historical cleanup operations failed"
        return
    fi

    set_step_result PASS \
        "Historical login, shell, selected OS logs and archived journals cleaned; active logging preserved"
}

step10_verify() {
    step10_audit
}
