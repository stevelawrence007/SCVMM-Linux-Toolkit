#!/usr/bin/env bash
#=============================================================================
# STEP 2 - SPECIALIZATION / CLOUD-INIT MANAGEMENT
# Ubuntu / Debian
#=============================================================================

set -o pipefail

STEP2_BACKUP_DIR="/var/backups/cloud-init"
STEP2_STATE_DIR="/var/lib/step2"
STEP2_STATE_FILE="$STEP2_STATE_DIR/desired-state"

STEP2_SERVICES=(
    cloud-init-local
    cloud-init-main
    cloud-init-network
    cloud-init-hotplugd
    cloud-init-hotplugd.socket
)

STEP2_DESIRED_STATE="disable"

#=============================================================================
# COLORS
#=============================================================================

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    RED=$'\033[31m'
    GREEN=$'\033[32m'
    YELLOW=$'\033[33m'
    CYAN=$'\033[36m'
    BOLD=$'\033[1m'
    RESET=$'\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    CYAN=''
    BOLD=''
    RESET=''
fi

#=============================================================================
# DISPLAY FUNCTIONS
#=============================================================================

show_heading() {
    clear
    echo "============================================================================="
    echo " STEP 2 - SPECIALIZATION / CLOUD-INIT"
    echo "============================================================================="
    echo
}

line() {
    printf '%s\n' "-----------------------------------------------------------------------------"
}

green()  { printf "%b%s%b" "$GREEN" "$1" "$RESET"; }
yellow() { printf "%b%s%b" "$YELLOW" "$1" "$RESET"; }
red()    { printf "%b%s%b" "$RED" "$1" "$RESET"; }

pause_menu() {
    echo
    read -r -p "Press ENTER to continue..."
}

confirm_action() {
    local answer
    echo
    read -r -p "Confirm operation? (yes/no): " answer
    [[ "$answer" == "yes" ]]
}

require_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "ERROR: Run this script as root."
        return 1
    fi
}

#=============================================================================
# INITIALIZATION
#=============================================================================

step2_init() {
    mkdir -p "$STEP2_BACKUP_DIR" "$STEP2_STATE_DIR"

    if [[ -f "$STEP2_STATE_FILE" ]]; then
        local saved
        saved=$(cat "$STEP2_STATE_FILE")

        case "$saved" in
            remove|disable|enable)
                STEP2_DESIRED_STATE="$saved"
                ;;
        esac
    fi
}

step2_save_desired() {
    printf '%s\n' "$STEP2_DESIRED_STATE" > "$STEP2_STATE_FILE"
    chmod 600 "$STEP2_STATE_FILE"
}

#=============================================================================
# PACKAGE DETECTION
#=============================================================================

step2_installed() {
    dpkg-query -W -f='${db:Status-Status}' cloud-init 2>/dev/null |
        grep -qx installed
}

step2_version() {
    if step2_installed; then
        dpkg-query -W -f='${Version}' cloud-init 2>/dev/null
    else
        echo "N/A"
    fi
}

step2_marker() {
    if [[ -f /etc/cloud/cloud-init.disabled ]]; then
        echo "PRESENT"
    else
        echo "ABSENT"
    fi
}

#=============================================================================
# SERVICE DETECTION
#=============================================================================

step2_service_exists() {

    local unit="$1"

    # Preserve explicit systemd unit extensions.
    # Default to .service when no extension is supplied.

    if [[ "$unit" != *.* ]]; then
        unit="${unit}.service"
    fi

    systemctl show "$unit" -p LoadState --value 2>/dev/null |
        grep -qx loaded
}

step2_service_enabled() {
    local state

    if ! step2_service_exists "$1"; then
        echo "MISSING"
        return
    fi

    state=$(systemctl is-enabled "$1" 2>/dev/null || true)

    case "$state" in
        enabled) echo "ENABLED" ;;
        disabled) echo "DISABLED" ;;
        masked|masked-runtime) echo "MASKED" ;;
        static) echo "STATIC" ;;
        indirect) echo "INDIRECT" ;;
        generated) echo "GENERATED" ;;
        linked|linked-runtime) echo "LINKED" ;;
        *) echo "UNKNOWN" ;;
    esac
}

step2_service_active() {
    if ! step2_service_exists "$1"; then
        echo "N/A"
        return
    fi

    local state
    state=$(systemctl is-active "$1" 2>/dev/null || true)

    case "$state" in
        active) echo "ACTIVE" ;;
        inactive) echo "INACTIVE" ;;
        failed) echo "FAILED" ;;
        activating) echo "ACTIVATING" ;;
        deactivating) echo "DEACTIVATING" ;;
        *) echo "UNKNOWN" ;;
    esac
}

#=============================================================================
# END OF PART 1
#=============================================================================
#########################################   Part 2 ############################################################
#=============================================================================
# BACKUP MANAGEMENT
#=============================================================================

step2_backup() {
    echo
    echo "Creating configuration backup..."

    mkdir -p "$STEP2_BACKUP_DIR"

    local stamp
    stamp=$(date +%Y%m%d_%H%M%S)

    local backup="$STEP2_BACKUP_DIR/cloud-init-$stamp.tar.gz"

    local dirs=()

    [[ -d /etc/cloud ]] && dirs+=(etc/cloud)
    [[ -d /etc/netplan ]] && dirs+=(etc/netplan)

    if [[ ${#dirs[@]} -eq 0 ]]; then
        echo "ERROR: No configuration directories found."
        return 1
    fi

    tar -czpf "$backup" -C / "${dirs[@]}" || return 1

    dpkg-query -W -f='${Package} ${Version}\n' cloud-init \
        > "${backup%.tar.gz}.package-info" 2>/dev/null || true

    echo
    green "BACKUP SUCCESSFUL"
    echo
    echo "$backup"
}

step2_ensure_backup() {
    local backups=("$STEP2_BACKUP_DIR"/cloud-init-*.tar.gz)

    if [[ -e "${backups[0]}" ]]; then
        return 0
    fi

    echo "No existing backup found."
    echo "Creating initial baseline backup."

    step2_backup
}

#=============================================================================
# LIST AVAILABLE BACKUPS
#=============================================================================

step2_list_backups() {
    local backups=("$STEP2_BACKUP_DIR"/cloud-init-*.tar.gz)

    echo
    echo "AVAILABLE CONFIGURATION BACKUPS"
    line

    if [[ ! -e "${backups[0]}" ]]; then
        yellow "NO BACKUPS AVAILABLE"
        echo
        return 1
    fi

    printf "%-5s %-40s %-10s\n" "NO." "BACKUP FILE" "SIZE"
    line

    local i=1
    local backup

    for backup in "${backups[@]}"; do

        local filename
        filename=$(basename "$backup")

        local size
        size=$(du -h "$backup" | awk '{print $1}')

        local date
        date=$(stat -c '%y' "$backup" | cut -d. -f1)

        printf "%-5s %-40s %-10s\n" "$i" "$filename" "$size"
        printf "      %s\n" "$date"

        ((i++))
    done

    line
}

#=============================================================================
# RESTORE SELECTED BACKUP
#=============================================================================

step2_restore() {
    show_heading

    echo "RESTORE CLOUD-INIT CONFIGURATION"
    line

    local backups=("$STEP2_BACKUP_DIR"/cloud-init-*.tar.gz)

    if [[ ! -e "${backups[0]}" ]]; then
        yellow "NO BACKUPS AVAILABLE"
        return 1
    fi

    step2_list_backups

    echo
    echo "Enter backup number, or 0 to cancel."

    local selection
    read -r -p "Selection: " selection

    [[ "$selection" == "0" ]] && return 0

    if [[ ! "$selection" =~ ^[0-9]+$ ]] ||
       (( selection < 1 || selection > ${#backups[@]} )); then
        red "INVALID SELECTION"
        return 1
    fi

    local backup="${backups[$((selection-1))]}"

    echo
    echo "Selected backup:"
    echo "$backup"

    tar -tzf "$backup" >/dev/null 2>&1 || {
        red "INVALID ARCHIVE"
        return 1
    }

    # Validate archive paths before extraction.

    local member

    while IFS= read -r member; do
        case "$member" in
            etc/cloud|etc/cloud/*|etc/netplan|etc/netplan/*)
                ;;
            *)
                red "UNEXPECTED ARCHIVE PATH"
                echo "$member"
                return 1
                ;;
        esac
    done < <(tar -tzf "$backup")

    echo
    yellow "WARNING"
    echo "Restoring Netplan may interrupt network connectivity."
    echo "Existing configuration may be overwritten."

    confirm_action || return 0

    echo
    echo "Creating pre-restore backup..."

    step2_backup || return 1

    echo
    echo "Restoring configuration..."

    tar -xzpf "$backup" -C / --no-same-owner || return 1

    green "RESTORE COMPLETED"
    echo
    echo "Runtime state was not restored."
}

#=============================================================================
# END OF PART 2
#=============================================================================
#######################################  Part3 ################################################################

#=============================================================================
# DISABLE CLOUD-INIT
#=============================================================================


#=============================================================================
# ENABLE / REINSTALL CLOUD-INIT
#=============================================================================

#=============================================================================
# DISABLE CLOUD-INIT - VERIFIED REMEDIATION
#=============================================================================

step2_disable() {

    show_heading

    echo "DISABLE CLOUD-INIT"
    line

    if ! step2_installed; then
        red "Cloud-init is not installed."
        return 1
    fi

    step2_ensure_backup || return 1

    echo
    echo "This operation will:"
    echo "  - Create the disabled marker."
    echo "  - Clean cloud-init runtime state."
    echo "  - Disable enabled services and sockets."
    echo "  - Remove systemd enablement links."
    echo "  - Verify the resulting configuration."

    confirm_action || return 0

    local failed=0
    local s
    local state
    local active
    local output

    #---------------------------------------------------------------------
    # BACKUP AND DISABLED MARKER
    #---------------------------------------------------------------------

    echo
    echo "Creating disabled marker..."

    mkdir -p /etc/cloud || return 1
    touch /etc/cloud/cloud-init.disabled || return 1

    echo
    echo "Cleaning cloud-init runtime state..."

    cloud-init clean --logs --seed || {
        red "Cloud-init cleanup failed."
        return 1
    }

    #---------------------------------------------------------------------
    # DISABLE SERVICES AND SOCKETS
    #---------------------------------------------------------------------

    echo
    echo "Processing systemd units..."
    line

    for s in "${STEP2_SERVICES[@]}"; do

        if ! step2_service_exists "$s"; then
            yellow "NOT INSTALLED: $s"
            continue
        fi

        state=$(systemctl is-enabled "$s" 2>/dev/null || true)
        active=$(systemctl is-active "$s" 2>/dev/null || true)

        echo
        echo "Unit: $s"
        echo "Current enablement: $state"
        echo "Current activity: $active"

        case "$state" in

            static|indirect|generated)

                echo "Non-disableable unit."

                if [[ "$active" == "active" ]]; then
                    output=$(systemctl stop "$s" 2>&1) || {
                        red "FAILED TO STOP: $s"
                        echo "$output"
                        ((failed++))
                    }
                fi
                ;;

            disabled|masked|masked-runtime)

                echo "Already disabled or masked."

                if [[ "$active" == "active" ]]; then
                    output=$(systemctl stop "$s" 2>&1) || {
                        red "FAILED TO STOP: $s"
                        echo "$output"
                        ((failed++))
                    }
                fi
                ;;

            *)

                echo "Disabling unit..."

                output=$(systemctl disable --now "$s" 2>&1)

                if [[ $? -ne 0 ]]; then
                    red "DISABLE FAILED: $s"
                    echo "$output"
                    ((failed++))
                else
                    green "DISABLE COMMAND COMPLETED: $s"
                    [[ -n "$output" ]] && echo "$output"
                fi
                ;;

        esac

    done

    #---------------------------------------------------------------------
    # SYSTEMD RELOAD
    #---------------------------------------------------------------------

    echo
    echo "Reloading systemd..."

    systemctl daemon-reload || {
        red "SYSTEMD RELOAD FAILED"
        return 1
    }

    #---------------------------------------------------------------------
    # VERIFY RESULTS
    #---------------------------------------------------------------------

    echo
    echo "VERIFYING FINAL STATE"
    line

    for s in "${STEP2_SERVICES[@]}"; do

        if ! step2_service_exists "$s"; then
            yellow "NOT INSTALLED: $s"
            continue
        fi

        state=$(systemctl is-enabled "$s" 2>/dev/null || true)
        active=$(systemctl is-active "$s" 2>/dev/null || true)

        case "$state" in

            disabled|masked|static|indirect|generated)

                if [[ "$active" == "inactive" ]]; then
                    green "PASS: $s - $state / $active"
                else
                    red "FAIL: $s - $state / $active"
                    ((failed++))
                fi
                ;;

            *)

                red "FAIL: $s - $state / $active"
                ((failed++))
                ;;

        esac

    done

    #---------------------------------------------------------------------
    # FINAL RESULT
    #---------------------------------------------------------------------

    echo
    line

    if (( failed > 0 )); then

        red "DISABLE OPERATION FAILED"
        echo "Failed checks: $failed"
        return 1

    else

        green "DISABLE OPERATION SUCCESSFUL"
        echo "All detected units meet the disable requirements."
        echo "Run menu option 7 to verify the complete configuration."

    fi

    echo
}

#############

#=============================================================================
# ENABLE CLOUD-INIT - VERIFIED REMEDIATION
#=============================================================================

step2_enable() {

    show_heading

    echo "ENABLE / REINSTALL CLOUD-INIT"
    line

    if ! step2_installed; then

        echo "Cloud-init is not installed."
        echo "Installing package..."

        apt-get update || return 1
        apt-get install -y cloud-init || return 1

    else

        echo "Cloud-init is already installed."
        echo
        echo "  1. Keep existing installation"
        echo "  2. Reinstall cloud-init"
        echo "  0. Cancel"
        echo

        local package_choice
        read -r -p "Selection: " package_choice

        case "$package_choice" in
            1)
                echo "Keeping existing installation."
                ;;
            2)
                step2_ensure_backup || return 1
                confirm_action || return 0
                apt-get install --reinstall -y cloud-init || return 1
                ;;
            0)
                return 0
                ;;
            *)
                red "Invalid selection."
                return 1
                ;;
        esac

    fi

    echo
    echo "SELECT CONFIGURATION"
    line

    echo "  1. Restore selected backup"
    echo "  2. Keep current configuration"
    echo "  0. Cancel"
    echo

    local choice
    read -r -p "Selection: " choice

    case "$choice" in
        1)
            step2_restore || return 1
            ;;
        2)
            echo "Keeping current configuration."
            ;;
        0)
            return 0
            ;;
        *)
            red "Invalid selection."
            return 1
            ;;
    esac

    #-----------------------------------------------------------------
    # REMOVE DISABLED MARKER
    #-----------------------------------------------------------------

    echo
    echo "Removing disabled marker..."

    rm -f /etc/cloud/cloud-init.disabled || return 1

    #-----------------------------------------------------------------
    # CLEAN RUNTIME STATE
    #-----------------------------------------------------------------

    echo
    echo "Cleaning cloud-init runtime state..."

    cloud-init clean --logs --seed || return 1

    #-----------------------------------------------------------------
    # ENABLE SERVICES AND SOCKETS
    #-----------------------------------------------------------------

    echo
    echo "ENABLING SYSTEMD UNITS"
    line

    local s
    local state
    local output
    local failed=0

    for s in "${STEP2_SERVICES[@]}"; do

        if ! step2_service_exists "$s"; then
            yellow "NOT INSTALLED: $s"
            continue
        fi

        state=$(systemctl is-enabled "$s" 2>/dev/null || true)

        echo
        echo "Processing: $s"
        echo "Current state: $state"

        # Static services cannot be enabled directly.
        if [[ "$state" == "static" ]]; then
            green "STATIC: $s"
            continue
        fi

        # Remove any existing mask.
        if [[ "$state" == masked || "$state" == masked-runtime ]]; then

            output=$(systemctl unmask "$s" 2>&1) || {
                red "UNMASK FAILED: $s"
                echo "$output"
                ((failed++))
                continue
            }

        fi

        # Enable without starting services immediately.
        if output=$(systemctl enable "$s" 2>&1); then

            green "ENABLE COMMAND SUCCESS: $s"
            [[ -n "$output" ]] && echo "$output"

        else

            red "ENABLE FAILED: $s"
            echo "$output"
            ((failed++))

        fi

    done

    #-----------------------------------------------------------------
    # RELOAD SYSTEMD
    #-----------------------------------------------------------------

    echo
    echo "Reloading systemd..."

    systemctl daemon-reload || return 1

    #-----------------------------------------------------------------
    # VERIFY ENABLEMENT
    #-----------------------------------------------------------------

    echo
    echo "VERIFYING ENABLED CONFIGURATION"
    line

    for s in "${STEP2_SERVICES[@]}"; do

        if ! step2_service_exists "$s"; then
            yellow "NOT INSTALLED: $s"
            continue
        fi

        state=$(systemctl is-enabled "$s" 2>/dev/null || true)

        case "$state" in

            enabled)
                green "PASS: $s - ENABLED"
                ;;

            static)
                green "PASS: $s - STATIC"
                ;;

            *)
                red "FAIL: $s - $state"
                ((failed++))
                ;;

        esac

    done

    #-----------------------------------------------------------------
    # FINAL RESULT
    #-----------------------------------------------------------------

    echo
    line

    if (( failed > 0 )); then

        red "ENABLE OPERATION FAILED"
        echo "Failed checks: $failed"
        return 1

    else

        green "ENABLE OPERATION SUCCESSFUL"
        echo "All detected units meet the enablement requirements."
        echo "Services have not been started immediately."
        echo "Run menu option 7 to verify the complete configuration."

    fi

    echo
}

#=============================================================================
# REMOVE CLOUD-INIT
#=============================================================================

step2_remove() {
    show_heading

    echo "REMOVE CLOUD-INIT"
    line

    if ! step2_installed; then
        echo "Cloud-init is already removed."
        return 0
    fi

    step2_ensure_backup || return 1

    echo
    red "WARNING: PACKAGE PURGE"

    echo "This operation will:"
    echo "  - Stop available cloud-init services."
    echo "  - Stop available cloud-init sockets."
    echo "  - Purge cloud-init."
    echo "  - Preserve configuration backups."

    echo
    yellow "This operation changes the installed package state."

    confirm_action || return 0

    local s

    for s in "${STEP2_SERVICES[@]}"; do

        if step2_service_exists "$s"; then
            systemctl stop "$s" 2>/dev/null || true
            systemctl disable "$s" 2>/dev/null || true
        fi

    done

    apt-get purge -y cloud-init || return 1

    echo
    green "CLOUD-INIT REMOVED"

    echo
    echo "Backups preserved in:"
    echo "$STEP2_BACKUP_DIR"
}

#=============================================================================
# SELECT DESIRED STATE
#=============================================================================

step2_set_desired() {
    show_heading

    echo "SELECT DESIRED TEST STATE"
    line

    echo "  1. REMOVE"
    echo "  2. DISABLE"
    echo "  3. ENABLE"
    echo

    local choice
    read -r -p "Selection: " choice

    case "$choice" in
        1) STEP2_DESIRED_STATE="remove" ;;
        2) STEP2_DESIRED_STATE="disable" ;;
        3) STEP2_DESIRED_STATE="enable" ;;
        *)
            red "INVALID SELECTION"
            return 1
            ;;
    esac

    step2_save_desired

    echo
    green "DESIRED STATE UPDATED"
    echo "Target: ${STEP2_DESIRED_STATE^^}"
}

#=============================================================================
# END OF REVISED PART 3
#=============================================================================

##########################################  Part 4 ############################################################

#=============================================================================
# STATUS DASHBOARD AND REMEDIATION ENGINE
# Ubuntu 26.04 compatible
#=============================================================================

step2_status() {

    local failures=0
    local warnings=0

    local package="ABSENT"
    local version="N/A"
    local marker

    local -a remediation=()
    local -a warning_list=()

    if step2_installed; then
        package="INSTALLED"
        version=$(step2_version)
    fi

    marker=$(step2_marker)

    local backups=("$STEP2_BACKUP_DIR"/cloud-init-*.tar.gz)
    local backup_count=0

    [[ -e "${backups[0]}" ]] && backup_count=${#backups[@]}

    #---------------------------------------------------------------------
    # CURRENT CONFIGURATION
    #---------------------------------------------------------------------

    echo "CURRENT CONFIGURATION"
    line

    printf "%-25s " "Package:"
    if [[ "$package" == "INSTALLED" ]]; then
        green "$package"
    else
        red "$package"
    fi
    echo

    printf "%-25s %s\n" "Version:" "$version"

####
printf "%-25s " "Disabled marker:"

if [[ "$STEP2_DESIRED_STATE" == "enable" ]]; then

    if [[ "$marker" == "ABSENT" ]]; then
        green "$marker"
    else
        red "$marker"
    fi

elif [[ "$STEP2_DESIRED_STATE" == "disable" ]]; then

    if [[ "$marker" == "PRESENT" ]]; then
        green "$marker"
    else
        red "$marker"
    fi

else
    yellow "$marker"
fi

echo
######
    #---------------------------------------------------------------------
    # SERVICE STATUS
    #---------------------------------------------------------------------

    echo
    echo "SERVICE STATUS"
    line

    printf "%-27s %-13s %-13s\n" "SERVICE" "ENABLED" "ACTIVE"
    line

    local s enabled active

    for s in "${STEP2_SERVICES[@]}"; do

        enabled=$(step2_service_enabled "$s")
        active=$(step2_service_active "$s")

        printf "%-27s " "$s"

####
case "$enabled" in

    DISABLED|ENABLED|STATIC|INDIRECT|GENERATED|MASKED)
        green "$enabled"
        ;;

    LINKED)
        green "$enabled"
        ;;

    MISSING)
        yellow "$enabled"
        ;;

    *)
        red "$enabled"
        ;;

esac
####
        printf "%*s" $((13-${#enabled})) ""
        printf " "

        case "$active" in
            ACTIVE|ACTIVATING)
                red "$active"
                ;;
            INACTIVE)
                green "$active"
                ;;
            *)
                yellow "$active"
                ;;
        esac

        echo

    done

    #---------------------------------------------------------------------
    # BACKUP STATUS
    #---------------------------------------------------------------------

    echo
    echo "BACKUP STATUS"
    line

    printf "%-25s %s\n" "Available backups:" "$backup_count"
    printf "%-25s %s\n" "Backup directory:" "$STEP2_BACKUP_DIR"

    #---------------------------------------------------------------------
    # DESIRED STATE
    #---------------------------------------------------------------------

    echo
    echo "DESIRED STATE VALIDATION"
    line

    echo "TEST TARGET: ${STEP2_DESIRED_STATE^^}"
    echo

    #---------------------------------------------------------------------
    # PACKAGE VALIDATION
    #---------------------------------------------------------------------

    if [[ "$STEP2_DESIRED_STATE" == "remove" ]]; then

        if [[ "$package" == "ABSENT" ]]; then
            printf "%-30s " "Package removed:"
            green "PASS"
            echo
        else
            printf "%-30s " "Package removed:"
            red "FAIL"
            echo

            ((failures++))

            remediation+=(
                "Cloud-init package is still installed."
                "Run menu option 4 - Remove cloud-init."
            )
        fi

    else

        if [[ "$package" == "INSTALLED" ]]; then
            printf "%-30s " "Package installed:"
            green "PASS"
            echo
        else
            printf "%-30s " "Package installed:"
            red "FAIL"
            echo

            ((failures++))

            remediation+=(
                "Cloud-init package is missing."
                "Run menu option 3 - Enable / Reinstall cloud-init."
            )
        fi

    fi

    #---------------------------------------------------------------------
    # MARKER VALIDATION
    #---------------------------------------------------------------------

    if [[ "$STEP2_DESIRED_STATE" == "disable" ]]; then

        if [[ "$marker" == "PRESENT" ]]; then
            printf "%-30s " "Disabled marker:"
            green "PASS"
            echo
        else
            printf "%-30s " "Disabled marker:"
            red "FAIL"
            echo

            ((failures++))

            remediation+=(
                "Cloud-init disabled marker is missing."
                "Expected: /etc/cloud/cloud-init.disabled"
                "Run menu option 2 - Disable cloud-init."
            )
        fi

    elif [[ "$STEP2_DESIRED_STATE" == "enable" ]]; then

        if [[ "$marker" == "ABSENT" ]]; then
            printf "%-30s " "Disabled marker removed:"
            green "PASS"
            echo
        else
            printf "%-30s " "Disabled marker removed:"
            red "FAIL"
            echo

            ((failures++))

            remediation+=(
                "Disabled marker still exists."
                "Run menu option 3 - Enable cloud-init."
            )
        fi

    fi

    #---------------------------------------------------------------------
    # SERVICE VALIDATION
    #---------------------------------------------------------------------

    if [[ "$STEP2_DESIRED_STATE" != "remove" &&
          "$package" == "INSTALLED" ]]; then

        for s in "${STEP2_SERVICES[@]}"; do

            enabled=$(step2_service_enabled "$s")
            active=$(step2_service_active "$s")

            case "$STEP2_DESIRED_STATE" in

                disable)

                    if [[ "$enabled" == "MISSING" ]]; then

                        ((warnings++))

                        warning_list+=(
                            "$s is not present as a systemd unit."
                            "Check package contents and installed service layout."
                        )

                        continue
                    fi

                    case "$enabled" in
                        ENABLED|LINKED|GENERATED)

                            ((failures++))

                            remediation+=(
                                "$s is still enabled."
                                "Run menu option 2 - Disable cloud-init."
                            )
                            ;;

                        STATIC|INDIRECT)
                            # These units cannot be disabled normally.
                            # Their runtime state is checked separately.
                            ;;

                        DISABLED|MASKED)
                            # Expected disabled state.
                            ;;

                        *)
                            ((warnings++))

                            warning_list+=(
                                "$s has an unrecognized enablement state: $enabled."
                                "Investigate with systemctl is-enabled $s."
                            )
                            ;;
                    esac

                    if [[ "$active" == "ACTIVE" ||
                          "$active" == "ACTIVATING" ]]; then

                        ((failures++))

                        remediation+=(
                            "$s is currently running."
                            "Stop it and investigate why it was started."
                        )

                    elif [[ "$active" == "FAILED" ]]; then

                        ((warnings++))

                        warning_list+=(
                            "$s is in FAILED state."
                            "Review journalctl -u $s before proceeding."
                        )

                    fi

                    ;;

                enable)

                    if [[ "$enabled" == "MISSING" ]]; then

                        ((warnings++))

                        warning_list+=(
                            "$s is missing."
                            "Investigate package files and systemd unit availability."
                        )

                        continue
                    fi

                    case "$enabled" in

                        DISABLED|MASKED)

                            ((failures++))

                            remediation+=(
                                "$s is not enabled."
                                "Run menu option 3 - Enable cloud-init."
                            )
                            ;;

                        ENABLED|STATIC|INDIRECT)
                            ;;

                        *)
                            ((warnings++))

                            warning_list+=(
                                "$s has an unrecognized enablement state: $enabled."
                                "Investigate systemd unit configuration."
                            )
                            ;;

                    esac

                    ;;

            esac

        done

    fi

    #---------------------------------------------------------------------
    # BACKUP VALIDATION
    #---------------------------------------------------------------------

    if (( backup_count == 0 )); then

        ((warnings++))

        warning_list+=(
            "No configuration backups are available."
            "Run menu option 1 - Create configuration backup."
        )

    fi

    #---------------------------------------------------------------------
    # REMEDIATION REPORT
    #---------------------------------------------------------------------

    echo
    line

    echo "REMEDIATION REPORT"
    line

    if (( failures == 0 && warnings == 0 )); then

        green "No remediation required."

    else

        if (( failures > 0 )); then

            red "FAILED CHECKS: $failures"
            echo

            local i=0

            while (( i < ${#remediation[@]} )); do

                echo
                red "[FAIL]"
                echo "${remediation[$i]}"

                ((i++))

                if (( i < ${#remediation[@]} )); then
                    echo "${remediation[$i]}"
                    ((i++))
                fi

            done

        fi

        if (( warnings > 0 )); then

            echo
            yellow "WARNINGS: $warnings"

            local w=0

            while (( w < ${#warning_list[@]} )); do

                echo
                yellow "[WARNING]"
                echo "${warning_list[$w]}"

                ((w++))

                if (( w < ${#warning_list[@]} )); then
                    echo "${warning_list[$w]}"
                    ((w++))
                fi

            done

        fi

    fi

    #---------------------------------------------------------------------
    # FINAL RESULT
    #---------------------------------------------------------------------

    echo
    line

    if (( failures > 0 )); then

        red "OVERALL RESULT: FAIL"
        echo "Remediation required: $failures failed checks."

    elif (( warnings > 0 )); then

        yellow "OVERALL RESULT: PASS WITH WARNINGS"
        echo "Configuration meets checked requirements."
        echo "Review warnings before accepting the test."

    else

        green "OVERALL RESULT: PASS"
        echo "All checked requirements satisfied."

    fi

    echo
    line
}

#=============================================================================
# VERIFICATION
#=============================================================================

step2_verify() {

    show_heading

    echo "VERIFICATION REPORT"
    line

    step2_status
}

#=============================================================================
# MAIN MENU
#=============================================================================

step2_menu() {

    require_root || exit 1

    step2_init

    while true; do

        show_heading

        step2_status

        echo
        echo "OPERATIONS"
        line

        echo "  1. Create configuration backup"
        echo "  2. Disable cloud-init"
        echo "  3. Enable / Reinstall cloud-init"
        echo "  4. Remove cloud-init"
        echo "  5. Restore selected backup"
        echo "  6. List available backups"
        echo "  7. Verify configuration"
        echo "  8. Select desired state"
        echo
        echo "  0. Exit"
        echo

        local choice

        read -r -p "Select operation: " choice

        case "$choice" in

            1)
                step2_backup
                pause_menu
                ;;

            2)
                step2_disable
                pause_menu
                ;;

            3)
                step2_enable
                pause_menu
                ;;

            4)
                step2_remove
                pause_menu
                ;;

            5)
                step2_restore
                pause_menu
                ;;

            6)
                show_heading
                step2_list_backups
                pause_menu
                ;;

            7)
                step2_verify
                pause_menu
                ;;

            8)
                step2_set_desired
                pause_menu
                ;;

            0)
                echo
                echo "Exiting Step 2."
                break
                ;;

            *)
                red "INVALID SELECTION"
                pause_menu
                ;;

        esac

    done
}

#=============================================================================
# START
#=============================================================================

step2_menu