#!/bin/bash

# LM Studio Launch Script with Version Management
# Usage: ./run_lmstudio.sh
#
# Features:
# - Auto-detects new AppImage versions in ~/Downloads
# - Manages installation in /opt/lmstudio
# - Tracks versions via lmstudio.version file
# - Auto-configures shell PATH and alias
# - Handles cleanup on exit

set -e

# Configuration
INSTALL_DIR="/opt/lmstudio"
VERSION_FILE="$INSTALL_DIR/lmstudio.version"
APPIMAGE_NAME="LMStudio.AppImage"
APPIMAGE_PATH="$INSTALL_DIR/$APPIMAGE_NAME"
DOWNLOADS_DIR="$HOME/Downloads"
DOWNLOAD_PATTERN="LM-Studio-*-x64.AppImage"

LMSTUDIO_CONFIG_DIR="$HOME/.lmstudio"
LMSTUDIO_CACHE_DIR="$HOME/.config/LM Studio"

# Script directory (for PATH configuration)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_CONFIG_MARKER="# LM Studio Launcher"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log() {
    echo -e "${GREEN}[$(date '+%H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date '+%H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date '+%H:%M:%S')] ERROR: $1${NC}"
}

info() {
    echo -e "${BLUE}[$(date '+%H:%M:%S')] $1${NC}"
}

# Extract version from AppImage filename
# Input: LM-Studio-0.3.33-1-x64.AppImage
# Output: 0.3.33-1
extract_version() {
    local filename="$1"
    local basename=$(basename "$filename")
    # Extract version pattern: X.Y.Z-N from LM-Studio-X.Y.Z-N-x64.AppImage
    echo "$basename" | sed -n 's/^LM-Studio-\([0-9]*\.[0-9]*\.[0-9]*-[0-9]*\)-x64\.AppImage$/\1/p'
}

# Compare two versions
# Returns: 0 if v1 > v2, 1 if v1 <= v2
is_newer_version() {
    local new_version="$1"
    local current_version="$2"

    # Split version and build number
    local new_semver="${new_version%-*}"
    local new_build="${new_version##*-}"
    local cur_semver="${current_version%-*}"
    local cur_build="${current_version##*-}"

    # Compare semver parts
    local new_major=$(echo "$new_semver" | cut -d. -f1)
    local new_minor=$(echo "$new_semver" | cut -d. -f2)
    local new_patch=$(echo "$new_semver" | cut -d. -f3)

    local cur_major=$(echo "$cur_semver" | cut -d. -f1)
    local cur_minor=$(echo "$cur_semver" | cut -d. -f2)
    local cur_patch=$(echo "$cur_semver" | cut -d. -f3)

    # Compare major
    if [ "$new_major" -gt "$cur_major" ] 2>/dev/null; then
        return 0
    elif [ "$new_major" -lt "$cur_major" ] 2>/dev/null; then
        return 1
    fi

    # Compare minor
    if [ "$new_minor" -gt "$cur_minor" ] 2>/dev/null; then
        return 0
    elif [ "$new_minor" -lt "$cur_minor" ] 2>/dev/null; then
        return 1
    fi

    # Compare patch
    if [ "$new_patch" -gt "$cur_patch" ] 2>/dev/null; then
        return 0
    elif [ "$new_patch" -lt "$cur_patch" ] 2>/dev/null; then
        return 1
    fi

    # Compare build number
    if [ "$new_build" -gt "$cur_build" ] 2>/dev/null; then
        return 0
    fi

    return 1
}

# Get current installed version
get_current_version() {
    if [ -f "$VERSION_FILE" ]; then
        cat "$VERSION_FILE"
    else
        echo ""
    fi
}

# Find newest AppImage in Downloads
find_newest_download() {
    local newest=""
    local newest_version=""

    for file in "$DOWNLOADS_DIR"/$DOWNLOAD_PATTERN; do
        [ -f "$file" ] || continue

        local version=$(extract_version "$file")
        if [ -z "$version" ]; then
            warn "Could not extract version from: $file"
            continue
        fi

        if [ -z "$newest_version" ]; then
            newest="$file"
            newest_version="$version"
        elif is_newer_version "$version" "$newest_version"; then
            newest="$file"
            newest_version="$version"
        fi
    done

    echo "$newest"
}

# Check installation directory exists and is writable
check_install_dir() {
    if [ ! -d "$INSTALL_DIR" ]; then
        error "Installation directory does not exist: $INSTALL_DIR"
        echo ""
        echo "Please create it manually with proper permissions:"
        echo "  sudo mkdir -p $INSTALL_DIR"
        echo "  sudo chown $USER:$USER $INSTALL_DIR"
        echo ""
        exit 1
    fi

    if [ ! -w "$INSTALL_DIR" ]; then
        error "Installation directory is not writable: $INSTALL_DIR"
        echo ""
        echo "Please fix permissions:"
        echo "  sudo chown $USER:$USER $INSTALL_DIR"
        echo ""
        exit 1
    fi
}

# Install or update AppImage
install_appimage() {
    local source_file="$1"
    local version="$2"

    log "Installing LM Studio version $version..."

    # Ensure install directory exists and is writable
    check_install_dir

    # Remove old AppImage if exists
    if [ -f "$APPIMAGE_PATH" ]; then
        log "Removing previous version..."
        rm -f "$APPIMAGE_PATH"
    fi

    # Move new AppImage to install directory
    log "Moving AppImage to $INSTALL_DIR..."
    mv "$source_file" "$APPIMAGE_PATH"

    # Make executable
    chmod +x "$APPIMAGE_PATH"

    # Update version file
    echo "$version" > "$VERSION_FILE"

    log "Successfully installed LM Studio version $version"
}

# Check for updates and install if newer version available
check_and_update() {
    local current_version=$(get_current_version)
    local newest_download=$(find_newest_download)

    if [ -z "$newest_download" ]; then
        if [ -z "$current_version" ]; then
            error "No LM Studio AppImage found in Downloads and none installed."
            error "Please download LM Studio AppImage to: $DOWNLOADS_DIR"
            exit 1
        fi
        info "No new downloads found. Using installed version: $current_version"
        return 0
    fi

    local new_version=$(extract_version "$newest_download")
    info "Found download: $newest_download (version: $new_version)"

    if [ -z "$current_version" ]; then
        log "No version currently installed. Installing..."
        install_appimage "$newest_download" "$new_version"

        # Clean up any other downloads of the same version
        cleanup_old_downloads "$new_version"
        return 0
    fi

    info "Current installed version: $current_version"

    if is_newer_version "$new_version" "$current_version"; then
        log "New version available: $new_version (current: $current_version)"
        install_appimage "$newest_download" "$new_version"

        # Clean up any other downloads
        cleanup_old_downloads "$new_version"
    else
        info "Installed version ($current_version) is up to date."

        # Optionally remove the download since it's not newer
        if [ "$new_version" = "$current_version" ]; then
            info "Removing duplicate download..."
            rm -f "$newest_download"
        fi
    fi
}

# Clean up old downloads from Downloads folder
cleanup_old_downloads() {
    local keep_version="$1"

    for file in "$DOWNLOADS_DIR"/$DOWNLOAD_PATTERN; do
        [ -f "$file" ] || continue

        local version=$(extract_version "$file")
        if [ "$version" != "$keep_version" ]; then
            info "Removing old download: $(basename "$file")"
            rm -f "$file"
        fi
    done
}

# Cleanup function for exit
CLEANUP_IN_PROGRESS=0
cleanup() {
    # Prevent recursive cleanup calls
    if [ "$CLEANUP_IN_PROGRESS" -eq 1 ]; then
        return
    fi
    CLEANUP_IN_PROGRESS=1

    # Disable signal handlers during cleanup
    trap '' SIGINT SIGTERM

    log "Received interrupt signal. Cleaning up..."

    # Kill LM Studio processes
    if [ -n "$LMSTUDIO_PID" ]; then
        log "Terminating LM Studio (PID: $LMSTUDIO_PID)..."
        kill -TERM "$LMSTUDIO_PID" 2>/dev/null || true

        # Wait for graceful shutdown (shorter wait)
        sleep 2

        # Force kill if still running
        if kill -0 "$LMSTUDIO_PID" 2>/dev/null; then
            warn "Force killing LM Studio..."
            kill -KILL "$LMSTUDIO_PID" 2>/dev/null || true
            sleep 1
        fi
    fi

    # Kill any remaining LM Studio related processes
    log "Cleaning up any remaining LM Studio processes..."
    pkill -9 -f "LM-Studio" 2>/dev/null || true
    pkill -9 -f "LMStudio.AppImage" 2>/dev/null || true

    # Clean up temporary files
    log "Cleaning up temporary files..."
    rm -rf /tmp/.mount_LM-Stu* 2>/dev/null || true

    # Clean up any lock files
    if [ -f "$LMSTUDIO_CONFIG_DIR/.lock" ]; then
        rm -f "$LMSTUDIO_CONFIG_DIR/.lock" 2>/dev/null || true
    fi

    log "Cleanup completed."
    exit 0
}

# Set up signal handlers
trap cleanup SIGINT SIGTERM

# Configure shell PATH and alias if not already set
configure_shell() {
    local config_file="$1"
    local add_alias="$2"

    # Skip if file doesn't exist
    [ -f "$config_file" ] || return 0

    # Skip if already configured
    if grep -q "$SHELL_CONFIG_MARKER" "$config_file" 2>/dev/null; then
        return 0
    fi

    log "Adding PATH to $config_file..."

    # Add configuration
    {
        echo ""
        echo "$SHELL_CONFIG_MARKER"
        echo "export PATH=\"\$PATH:$SCRIPT_DIR\""
        if [ "$add_alias" = "true" ]; then
            echo "alias lmstudio='run_lmstudio.sh'"
        fi
    } >> "$config_file"

    return 1  # Signal that changes were made
}

setup_shell_config() {
    local changes_made=0

    # Configure .bashrc (interactive bash - with alias)
    if [ -f "$HOME/.bashrc" ]; then
        configure_shell "$HOME/.bashrc" "true" || changes_made=1
    fi

    # Configure .profile (login shell - PATH only, no alias)
    if [ -f "$HOME/.profile" ]; then
        configure_shell "$HOME/.profile" "false" || changes_made=1
    fi

    # Configure .zshrc (interactive zsh - with alias)
    if [ -f "$HOME/.zshrc" ]; then
        configure_shell "$HOME/.zshrc" "true" || changes_made=1
    fi

    if [ $changes_made -eq 1 ]; then
        info "Shell configuration updated. Run 'source ~/.bashrc' or restart terminal to use 'lmstudio' command."
    fi
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================

log "LM Studio Launcher"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Step 0: Setup shell configuration (PATH and alias)
setup_shell_config

# Step 1: Check for updates
info "Checking for updates..."
check_and_update

# Step 2: Verify AppImage exists
if [ ! -f "$APPIMAGE_PATH" ]; then
    error "LM Studio AppImage not found at: $APPIMAGE_PATH"
    error "Please download LM Studio AppImage to: $DOWNLOADS_DIR"
    exit 1
fi

# Step 3: Ensure executable
if [ ! -x "$APPIMAGE_PATH" ]; then
    log "Making AppImage executable..."
    chmod +x "$APPIMAGE_PATH"
fi

# Step 4: Check for running instances
if pgrep -f "LM-Studio" > /dev/null || pgrep -f "LMStudio" > /dev/null; then
    warn "LM Studio appears to be already running."
    read -p "Do you want to kill existing instances and continue? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        log "Killing existing LM Studio instances..."
        pkill -f "LM-Studio" 2>/dev/null || true
        pkill -f "LMStudio" 2>/dev/null || true
        sleep 2
    else
        log "Exiting..."
        exit 0
    fi
fi

# Step 5: Create necessary directories
log "Setting up directories..."
mkdir -p "$LMSTUDIO_CONFIG_DIR" 2>/dev/null || true
mkdir -p "$LMSTUDIO_CACHE_DIR" 2>/dev/null || true

# Step 6: Display system info
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
log "System Information:"
echo "  - User: $(whoami)"
echo "  - Working Directory: $(pwd)"
echo "  - Display: ${DISPLAY:-'Not set'}"
echo "  - Install Directory: $INSTALL_DIR"
echo "  - Version: $(get_current_version)"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Step 7: Launch LM Studio
log "Launching LM Studio..."
log "Press Ctrl+C to stop and cleanup"

# Launch with --no-sandbox flag (required for AppImage)
"$APPIMAGE_PATH" --no-sandbox &
LMSTUDIO_PID=$!

log "LM Studio started with PID: $LMSTUDIO_PID"

# Wait for process to complete or be interrupted
wait $LMSTUDIO_PID

# If we reach here, the process exited normally
log "LM Studio exited normally."
