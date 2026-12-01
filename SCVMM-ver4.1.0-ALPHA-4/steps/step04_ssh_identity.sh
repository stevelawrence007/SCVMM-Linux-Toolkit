
#!/usr/bin/env bash

step04_audit() {
    local key_count

    key_count=$(find /etc/ssh -maxdepth 1 -type f -name 'ssh_host_*' 2>/dev/null | wc -l)

    if (( key_count > 0 )); then
        set_step_result WARN "$key_count SSH host-key files remain; template cleanup required"
        return
    fi

    if [[ ! -x /usr/bin/ssh-keygen ]]; then
        set_step_result FAIL "ssh-keygen missing"
        return
    fi

    if [[ "$(systemctl is-enabled sshd-keygen.service 2>/dev/null)" != "enabled" ]]; then
        set_step_result FAIL "Native SSH host-key generation service is not enabled"
        return
    fi

    if [[ "$(systemctl is-enabled ssh.service 2>/dev/null)" != "enabled" ]]; then
        set_step_result FAIL "SSH service is not enabled"
        return
    fi

    set_step_result PASS "SSH host keys absent; Ubuntu native first-boot key generation enabled"
}

step04_fix() {
    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required; run toolkit with sudo"
        return
    fi

    if [[ ! -x /usr/bin/ssh-keygen ]]; then
        set_step_result FAIL "ssh-keygen missing; install openssh-server"
        return
    fi

    # Remove template-specific SSH host identity.
    rm -f /etc/ssh/ssh_host_*

    # Preserve Ubuntu native first-boot key generation.
    systemctl enable sshd-keygen.service ssh.service || {
        set_step_result FAIL "Unable to enable SSH key generation or SSH service"
        return
    }

    set_step_result PASS "Template SSH host keys removed; Ubuntu native regeneration enabled"
}

step04_verify() {
    step04_audit
}
