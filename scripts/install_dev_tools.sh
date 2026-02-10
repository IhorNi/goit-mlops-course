#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOGFILE="$SCRIPT_DIR/install.log"
REQUIRED_PYTHON_MINOR=11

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

# Find python3 >= 3.11 and set PYTHON_BIN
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

# --------------- Python >= 3.11 ---------------

install_python() {
    if find_python; then
        log "Python >= 3.11 is already installed: $($PYTHON_BIN --version)"
        return
    fi

    log "Installing Python 3.11..."
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y software-properties-common > /dev/null 2>&1
    sudo add-apt-repository -y ppa:deadsnakes/ppa > /dev/null 2>&1
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y python3.11 python3.11-venv python3.11-distutils > /dev/null 2>&1
    sudo update-alternatives --install /usr/bin/python3 python3 /usr/bin/python3.11 1 > /dev/null 2>&1

    find_python || error_exit "Python >= 3.11 installation failed."
    log "Python installed: $($PYTHON_BIN --version)"
}

# --------------- AWS CLI ---------------

install_awscli() {
    if command_exists aws; then
        log "AWS CLI is already installed: $(aws --version)"
        return
    fi

    log "Installing AWS CLI..."
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y unzip curl > /dev/null 2>&1

    local tmpdir
    tmpdir=$(mktemp -d)
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "$tmpdir/awscliv2.zip"
    unzip -q "$tmpdir/awscliv2.zip" -d "$tmpdir"
    sudo "$tmpdir/aws/install" > /dev/null 2>&1
    rm -rf "$tmpdir"

    command_exists aws || error_exit "AWS CLI installation failed."
    log "AWS CLI installed: $(aws --version)"
}

# --------------- Terraform ---------------

install_terraform() {
    if command_exists terraform; then
        log "Terraform is already installed: $(terraform --version | head -1)"
        return
    fi

    log "Installing Terraform..."
    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y gnupg software-properties-common curl > /dev/null 2>&1

    curl -fsSL https://apt.releases.hashicorp.com/gpg | \
        sudo apt-key add - > /dev/null 2>&1

    echo \
      "deb https://apt.releases.hashicorp.com \
      $(. /etc/os-release && echo "$VERSION_CODENAME") main" | \
      sudo tee /etc/apt/sources.list.d/hashicorp.list > /dev/null

    sudo apt-get update -y > /dev/null 2>&1
    sudo apt-get install -y terraform > /dev/null 2>&1

    command_exists terraform || error_exit "Terraform installation failed."
    log "Terraform installed: $(terraform --version | head -1)"
}

# --------------- Helm ---------------

install_helm() {
    if command_exists helm; then
        log "Helm is already installed: $(helm version --short)"
        return
    fi

    log "Installing Helm..."
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash > /dev/null 2>&1

    command_exists helm || error_exit "Helm installation failed."
    log "Helm installed: $(helm version --short)"
}

# --------------- version summary ---------------

print_versions() {
    log ""
    log "========== Installed versions =========="

    if find_python; then
        log "  Python:          $($PYTHON_BIN --version)"
    fi

    if command_exists aws; then
        log "  AWS CLI:         $(aws --version)"
    fi

    if command_exists terraform; then
        log "  Terraform:       $(terraform --version | head -1)"
    fi

    if command_exists helm; then
        log "  Helm:            $(helm version --short)"
    fi

    log "========================================"
}

# --------------- main ---------------

main() {
    log "===== install_dev_tools.sh started ====="
    log "OS: $(uname -s) $(uname -r)"

    install_python
    install_awscli
    install_terraform
    install_helm

    print_versions

    log "===== install_dev_tools.sh finished ====="
}

main "$@"