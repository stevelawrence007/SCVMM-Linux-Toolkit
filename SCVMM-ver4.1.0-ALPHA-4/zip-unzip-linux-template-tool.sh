
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# SCVMM LINUX TEMPLATE ZIP / UNZIP TOOL
# ==========================================================

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_DEST="/opt/administrator/scvmm-template-creator"

RUN_UID="${SUDO_UID:-$(id -u)}"
RUN_GID="${SUDO_GID:-$(id -g)}"
RUN_USER="$(getent passwd "$RUN_UID" | cut -d: -f1)"

# ----------------------------------------------------------
# REQUIRE ROOT
# ----------------------------------------------------------

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Please run:"
    echo "sudo bash ./zip-unzip-linux-template-tool.sh"
    exit 1
fi

# ----------------------------------------------------------
# REQUIRE ZIP UTILITIES
# ----------------------------------------------------------

if ! command -v zip >/dev/null 2>&1 ||
   ! command -v unzip >/dev/null 2>&1; then
    echo "Installing ZIP utilities..."
    apt-get update
    apt-get install -y zip unzip
fi


# ----------------------------------------------------------
# CREATE ZIP - AUTOMATICALLY INCREMENT FILENAME
# ----------------------------------------------------------

create_zip() {
    local source_dir source_name zip_name zip_path
    local base_name counter

    echo
    echo "========== CREATE TEMPLATE ZIP =========="
    echo
    echo "1. Use this script's folder:"
    echo "   $SCRIPT_DIR"
    echo
    echo "2. Select another folder"

    read -rp "Choose source [1/2]: " choice

    case "$choice" in
        1)
            source_dir="$SCRIPT_DIR"
            ;;
        2)
            read -rp "Enter full source folder path: " source_dir
            source_dir="${source_dir/#\~/$HOME}"
            ;;
        *)
            echo "Invalid selection."
            return
            ;;
    esac

    if [[ ! -d "$source_dir" ]]; then
        echo "ERROR: Source folder does not exist."
        return
    fi

    source_dir="$(realpath "$source_dir")"

    if [[ ! -f "$source_dir/manager.sh" ]]; then
        echo "ERROR: manager.sh not found in source folder."
        echo "Select the root folder of the SCVMM tool."
        return
    fi

    source_name="$(basename "$source_dir")"

    echo
    read -rp "ZIP filename [${source_name}.zip]: " zip_name
    zip_name="${zip_name:-${source_name}.zip}"

    [[ "$zip_name" == *.zip ]] || zip_name="${zip_name}.zip"

    if [[ "$zip_name" == */* ]]; then
        echo "ERROR: Enter a filename, not a path."
        return
    fi

    base_name="${zip_name%.zip}"
    zip_path="$SCRIPT_DIR/$zip_name"
    counter=1

    # Find the next available filename.
    while [[ -e "$zip_path" ]]; do
        zip_path="$SCRIPT_DIR/${base_name}-${counter}.zip"
        ((counter+=1))
    done

    echo
    echo "Creating archive..."
    echo "Source: $source_dir"
    echo "Output: $zip_path"
    echo

    if ! (
        cd "$source_dir"

        zip -r "$zip_path" . \
            -x '*.zip' \
            -x '.git/*' \
            -x '*/.git/*'
    ); then
        rm -f -- "$zip_path"
        echo "ERROR: ZIP creation failed."
        return 1
    fi

    if [[ -n "$RUN_USER" ]]; then
        chown "$RUN_UID:$RUN_GID" "$zip_path"
    fi

    echo
    echo "=============================================="
    echo "           ZIP CREATED SUCCESSFULLY"
    echo "=============================================="
    echo
    echo "Filename: $(basename "$zip_path")"
    echo "Location: $zip_path"
    echo
}

# ----------------------------------------------------------
# EXTRACT ZIP
# ----------------------------------------------------------

extract_zip() {
    local -a zip_files
    local choice zip_file destination manager_file tool_dir
    local count=0

    echo
    echo "========== EXTRACT TEMPLATE ZIP =========="
    echo
    echo "ZIP files available in:"
    echo "$SCRIPT_DIR"
    echo

    mapfile -d '' zip_files < <(
        find "$SCRIPT_DIR" -maxdepth 1 -type f \
            -iname '*.zip' -print0 | sort -z
    )

    if (( ${#zip_files[@]} == 0 )); then
        echo "No ZIP files found."
        return
    fi

    for file in "${zip_files[@]}"; do
        ((count+=1))
        printf "%d. %s\n" "$count" "$(basename "$file")"
    done

    echo
    read -rp "Select ZIP number (0 = cancel): " choice

    [[ "$choice" =~ ^[0-9]+$ ]] || {
        echo "Invalid selection."
        return
    }

    if (( choice == 0 )); then
        return
    fi

    if (( choice < 1 || choice > ${#zip_files[@]} )); then
        echo "Invalid selection."
        return
    fi

    zip_file="${zip_files[$((choice-1))]}"

    echo
    read -rp "Destination [$DEFAULT_DEST]: " destination
    destination="${destination:-$DEFAULT_DEST}"
    destination="${destination/#\~/$HOME}"

    if [[ "$destination" != /* ]]; then
        echo "ERROR: Destination must be an absolute path."
        return
    fi

    if [[ -e "$destination" && ! -d "$destination" ]]; then
        echo "ERROR: Destination exists but is not a directory."
        return
    fi

    mkdir -p "$destination"

    if find "$destination" -mindepth 1 -print -quit | grep -q .; then
        echo
        echo "WARNING: Destination is not empty:"
        echo "$destination"
        read -rp "Continue and allow existing files to be overwritten? [y/N]: " confirm

        [[ "$confirm" =~ ^[Yy]$ ]] || {
            echo "Extraction cancelled."
            return
        }
    fi

    echo
    echo "Extracting:"
    echo "$zip_file"
    echo
    echo "Destination:"
    echo "$destination"
    echo

    unzip -o "$zip_file" -d "$destination"

    echo
    echo "Locating manager.sh..."

    manager_file="$(
        find "$destination" -type f -name manager.sh -print -quit
    )"

    if [[ -z "$manager_file" ]]; then
        echo "ERROR: manager.sh was not found."
        echo "Extraction completed, but installation is incomplete."
        return
    fi

    tool_dir="$(dirname "$manager_file")"

    echo "Setting permissions..."

    find "$tool_dir" -type f -name '*.sh' \
        -exec chmod 755 {} +

    chmod 755 "$manager_file"

    # Restore ownership to the invoking administrator.
    if [[ -n "$RUN_USER" && "$RUN_UID" -ne 0 ]]; then
        chown -R "$RUN_UID:$RUN_GID" "$destination"
    fi

    echo
    echo "=============================================="
    echo "       TEMPLATE EXTRACTION COMPLETE"
    echo "=============================================="
    echo
    echo "Installation directory:"
    echo "$tool_dir"
    echo
    echo "MANAGER LAUNCH COMMAND:"
    echo
    echo "cd \"$tool_dir\""
    echo "sudo bash ./manager.sh"
    echo
    echo "=============================================="

    echo
    read -rp "Launch manager now? [y/N]: " launch

    if [[ "$launch" =~ ^[Yy]$ ]]; then
        cd "$tool_dir"
        bash ./manager.sh
    fi
}

# ----------------------------------------------------------
# MAIN MENU
# ----------------------------------------------------------

while true; do
    clear 2>/dev/null || true

    echo
    echo "================================================"
    echo "     SCVMM LINUX TEMPLATE ZIP / UNZIP TOOL"
    echo "================================================"
    echo
    echo "  1. CREATE ZIP"
    echo
    echo "  2. UNZIP TEMPLATE"
    echo
    echo "  3. EXIT"
    echo
    echo "================================================"
    echo

    read -rp "Select an option [1-3]: " selection

    case "$selection" in
        1)
            create_zip
            ;;
        2)
            extract_zip
            ;;
        3)
            echo
            echo "Exiting SCVMM ZIP / UNZIP TOOL."
            exit 0
            ;;
        *)
            echo "Invalid selection."
            ;;
    esac

    echo
    read -rp "Press Enter to return to the main menu..."
done
