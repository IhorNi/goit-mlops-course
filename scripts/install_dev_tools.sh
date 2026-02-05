#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOGFILE="$SCRIPT_DIR/install.log"
REQUIRED_PYTHON_MINOR=9

# --------------- helpers ---------------

log() {
    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
    echo "$msg" | tee -a "$LOGFILE"
}

error_exit() {
    log "ERROR: $*"
    exit 1
}

command_exists() {
    command -v "$1" &>/dev/null
}

# Find python3 >= 3.9 and set PYTHON_BIN
find_python() {
    for candidate in python3 python; do
        if command_exists "$candidate"; then
            local ver major minor
            ver=$("$candidate" --version 2>&1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
            major=$(echo "$ver" | cut -d. -f1)
            minor=$(echo "$ver" | cut -d. -f2)
            if [[ "$major" -eq 3 && "$minor" -ge $REQUIRED_PYTHON_MINOR ]]; then
                PYTHON_BIN="$candidate"
                return 0
            fi
        fi
    done
    return 1
}

# --------------- Docker ---------------

install_docker() {
    if command_exists docker; then
        log "Docker is already installed: $(docker --version)"
        return
    fi

    log "Installing Docker..."
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y ca-certificates curl gnupg > /dev/null 2>&1

    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
        sudo gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
    sudo chmod a+r /etc/apt/keyrings/docker.gpg

    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
      https://download.docker.com/linux/ubuntu \
      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
      sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y docker-ce docker-ce-cli containerd.io > /dev/null 2>&1

    log "Docker installed: $(docker --version)"
}

# --------------- Docker Compose ---------------

install_docker_compose() {
    if command_exists docker && docker compose version &>/dev/null; then
        log "Docker Compose (plugin) is already installed: $(docker compose version)"
        return
    fi

    if command_exists docker-compose; then
        log "Docker Compose (standalone) is already installed: $(docker-compose --version)"
        return
    fi

    log "Installing Docker Compose plugin..."
    sudo apt-get install -y docker-compose-plugin > /dev/null 2>&1
    log "Docker Compose installed."
}

# --------------- Python >= 3.9 ---------------

install_python() {
    if find_python; then
        log "Python >= 3.9 is already installed: $($PYTHON_BIN --version)"
        return
    fi

    log "Installing Python >= 3.9..."
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y software-properties-common > /dev/null 2>&1
    sudo add-apt-repository -y ppa:deadsnakes/ppa > /dev/null 2>&1
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y python3.11 python3.11-venv python3.11-distutils > /dev/null 2>&1
    sudo update-alternatives --install /usr/bin/python3 python3 /usr/bin/python3.11 1 > /dev/null 2>&1

    find_python || error_exit "Python >= 3.9 installation failed."
    log "Python installed: $($PYTHON_BIN --version)"
}

# --------------- uv ---------------

install_uv() {
    if command_exists uv; then
        log "uv is already installed: $(uv --version)"
        return
    fi

    log "Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh > /dev/null 2>&1

    # Add to PATH for current session
    export PATH="$HOME/.local/bin:$PATH"

    command_exists uv || error_exit "uv installation failed."
    log "uv installed: $(uv --version)"
}

# --------------- Python packages via uv ---------------

install_packages() {
    log "Installing Python dependencies from requirements.txt..."
    (cd "$SCRIPT_DIR" && uv pip install --system -r requirements.txt > /dev/null 2>&1)
    log "Dependencies installed."
}

# --------------- version summary ---------------

print_versions() {
    log ""
    log "========== Installed versions =========="

    if command_exists docker; then
        log "  Docker:          $(docker --version)"
    fi

    if command_exists docker && docker compose version &>/dev/null; then
        log "  Docker Compose:  $(docker compose version)"
    elif command_exists docker-compose; then
        log "  Docker Compose:  $(docker-compose --version)"
    fi

    if find_python; then
        log "  Python:          $($PYTHON_BIN --version)"
    fi

    if command_exists uv; then
        log "  uv:              $(uv --version)"

        for pkg in django torch torchvision pillow; do
            local ver
            ver=$(cd "$SCRIPT_DIR" && uv pip show "$pkg" 2>/dev/null | grep -i '^Version:' | awk '{print $2}') || true
            if [[ -n "$ver" ]]; then
                log "  $pkg:$(printf '%*s' $((15 - ${#pkg})) '')$ver"
            fi
        done
    fi

    log "========================================"
}

# --------------- main ---------------

main() {
    log "===== install_dev_tools.sh started ====="
    log "OS: $(uname -s) $(uname -r)"

    install_docker
    install_docker_compose
    install_python
    install_uv
    install_packages

    print_versions

    log "===== install_dev_tools.sh finished ====="
}

main "$@"
