
#!/usr/bin/env bash

# ==========================================================
# SCVMM TEMPLATE PREPARATION MANAGER
# STEP 05 - MACHINE ID / D-BUS IDENTITY
#
# Purpose:
# Prepare a returned Ubuntu VM for golden-image capture.
#
# Prepared state:
#   /etc/machine-id                 Empty regular file
#   /var/lib/dbus/machine-id        Symlink to /etc/machine-id
#
# The deployed VM generates its own identity during boot.
# ==========================================================

step05_audit() {
    local machine_id="/etc/machine-id"
    local dbus_id="/var/lib/dbus/machine-id"

    # 1. Machine ID must exist as a regular file.
    if [[ ! -f "$machine_id" || -L "$machine_id" ]]; then
        set_step_result FAIL \
            "/etc/machine-id missing, invalid or symbolic link"
        return
    fi

    # 2. Prepared template must have an empty machine ID.
    if [[ -s "$machine_id" ]]; then
        set_step_result FAIL \
            "Machine ID populated; template identity cleanup required"
        return
    fi

    # 3. D-Bus must use the canonical machine ID.
    if [[ ! -L "$dbus_id" ]]; then
        set_step_result FAIL \
            "D-Bus machine-id is not a symbolic link"
        return
    fi

    if [[ "$(readlink "$dbus_id")" != "$machine_id" ]]; then
        set_step_result FAIL \
            "D-Bus machine-id points to an incorrect target"
        return
    fi

    # 4. Verify expected permissions.
    if [[ "$(stat -c '%a' "$machine_id" 2>/dev/null)" != 444 ]]; then
        set_step_result WARN \
            "Machine ID is empty but permissions are not 0444"
        return
    fi

    set_step_result PASS \
        "Template identity clean; empty machine-id and canonical D-Bus symlink verified"
}


step05_fix() {
    local machine_id="/etc/machine-id"
    local dbus_dir="/var/lib/dbus"
    local dbus_id="$dbus_dir/machine-id"
    local temp_dir=""

    # Root required.
    if [[ $EUID -ne 0 ]]; then
        set_step_result FAIL \
            "Root privileges required; run toolkit with sudo"
        return 1
    fi

    echo "Step 05: Preparing VM machine identity for template capture"

    # 1. Ensure machine-id is a regular file.
    if [[ -L "$machine_id" ]]; then
        set_step_result FAIL \
            "/etc/machine-id is a symbolic link; refusing unsafe modification"
        return 1
    fi

    if [[ -e "$machine_id" && ! -f "$machine_id" ]]; then
        set_step_result FAIL \
            "/etc/machine-id exists but is not a regular file"
        return 1
    fi

    if [[ ! -e "$machine_id" ]]; then
        install -o root -g root -m 0444 /dev/null "$machine_id" || {
            set_step_result FAIL \
                "Unable to create /etc/machine-id"
            return 1
        }
    fi

    # 2. Ensure D-Bus directory exists.
    mkdir -p "$dbus_dir" || {
        set_step_result FAIL \
            "Unable to create D-Bus directory"
        return 1
    }

    # 3. Correct D-Bus symlink without leaving a missing link
    #    if replacement fails.
    if [[ ! -L "$dbus_id" ]] ||
       [[ "$(readlink "$dbus_id" 2>/dev/null)" != "$machine_id" ]]; then

        temp_dir="$(mktemp -d "$dbus_dir/.scvmm-machine-id.XXXXXX")" || {
            set_step_result FAIL \
                "Unable to create temporary D-Bus link directory"
            return 1
        }

        if ! ln -s "$machine_id" "$temp_dir/machine-id"; then
            rmdir "$temp_dir" 2>/dev/null || true
            set_step_result FAIL \
                "Unable to prepare D-Bus machine-id symlink"
            return 1
        fi

        if ! mv -Tf "$temp_dir/machine-id" "$dbus_id"; then
            rm -rf -- "$temp_dir"
            set_step_result FAIL \
                "Unable to install canonical D-Bus machine-id symlink"
            return 1
        fi

        rmdir "$temp_dir" || true
    fi

    # 4. Clear the existing machine ID.
    if ! truncate -s 0 "$machine_id"; then
        set_step_result FAIL \
            "Unable to clear /etc/machine-id"
        return 1
    fi

    # 5. Restore expected ownership and permissions.
    if ! chown root:root "$machine_id" ||
       ! chmod 0444 "$machine_id"; then
        set_step_result FAIL \
            "Unable to set machine-id ownership or permissions"
        return 1
    fi

    echo "CLEANED: /etc/machine-id"
    echo "VERIFIED: /var/lib/dbus/machine-id symlink"

    # 6. Independently audit the resulting state.
    step05_audit
}


step05_verify() {
    step05_audit
}
