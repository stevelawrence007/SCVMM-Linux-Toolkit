#!/usr/bin/env bash

SCVMM_NETPLAN_FILE="/etc/netplan/01-scvmm-template.yaml"

step07_validate_staged() {
    local stage="$1"

    mkdir -p "$stage/etc/netplan" || return 1

    cat > "$stage/etc/netplan/01-scvmm-template.yaml" <<'YAML'
network:
  version: 2
  renderer: NetworkManager
  ethernets:
    eth0:
      dhcp4: false
      dhcp6: false
      optional: true
YAML

    chmod 600 "$stage/etc/netplan/01-scvmm-template.yaml" || return 1

    netplan generate --root-dir "$stage"
}

step07_audit() {
    local stage

    if [[ ! -f "$SCVMM_NETPLAN_FILE" ]]; then
        set_step_result WARN "Original network configuration requires SCVMM template cleanup"
        return
    fi

    if find /etc/netplan -maxdepth 1 -type f \
        \( -name '*.yaml' -o -name '*.yml' \) \
        ! -name '01-scvmm-template.yaml' | grep -q .; then
        set_step_result WARN "Additional machine-specific Netplan files remain"
        return
    fi

    if grep -RniE \
        'macaddress:|^[[:space:]]*(addresses|gateway4|nameservers|uuid):' \
        /etc/netplan/ 2>/dev/null; then
        set_step_result WARN "Machine-specific network identity remains"
        return
    fi

    stage=$(mktemp -d) || {
        set_step_result FAIL "Unable to create Netplan validation directory"
        return
    }

    if ! step07_validate_staged "$stage" >/dev/null 2>&1; then
        rm -rf "$stage"
        set_step_result FAIL "SCVMM Netplan configuration validation failed"
        return
    fi

    rm -rf "$stage"

    set_step_result PASS "Generic Hyper-V network configuration validated; no inherited MAC or static IP"
}

step07_fix() {
    local timestamp backup stage target

    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL "Root privileges required"
        return
    fi

    timestamp=$(date +%Y%m%d-%H%M%S)
    backup="/var/backups/scvmm-step07/$timestamp"
    stage=$(mktemp -d) || {
        set_step_result FAIL "Unable to create staging directory"
        return
    }

    mkdir -p "$backup" || {
        rm -rf "$stage"
        set_step_result FAIL "Unable to create backup directory"
        return
    }

    # Preserve the complete original Netplan configuration.
    cp -a /etc/netplan "$backup/" || {
        rm -rf "$stage"
        set_step_result FAIL "Unable to back up original Netplan configuration"
        return
    }

    # Build and validate the replacement before touching live files.
    if ! step07_validate_staged "$stage" >/dev/null 2>&1; then
        rm -rf "$stage"
        set_step_result FAIL "Replacement Netplan configuration failed staging validation"
        return
    fi

    target="$stage/etc/netplan/01-scvmm-template.yaml"

    # Install the generic configuration.
    install -m 600 "$target" "$SCVMM_NETPLAN_FILE" || {
        rm -rf "$stage"
        set_step_result FAIL "Unable to install generic Netplan configuration"
        return
    }

    # Remove previous machine-specific YAML configurations.
    find /etc/netplan -maxdepth 1 -type f \
        \( -name '*.yaml' -o -name '*.yml' \) \
        ! -name '01-scvmm-template.yaml' -delete

    # Generate backend configuration without applying it.
    if ! netplan generate; then
        echo "Restoring original Netplan configuration..."

        rm -rf /etc/netplan
        cp -a "$backup/netplan" /etc/netplan
        netplan generate

        rm -rf "$stage"
        set_step_result FAIL "Netplan generation failed; original configuration restored"
        return
    fi

    rm -rf "$stage"

    set_step_result PASS "Generic SCVMM network template installed; original configuration backed up; networking not restarted"
}

step07_verify() {
    step07_audit
}
