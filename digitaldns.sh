#!/usr/bin/env bash
set -o pipefail
# ============================================================
# DigitalDNS Installer & Manager
# Version: 1.1.0
# Description: Complete installation and management CLI for DigitalDNS
# ============================================================

# ------------------------------------------------------------------
# CONFIGURATION CONSTANTS - EDIT THESE VALUES AS NEEDED
# ------------------------------------------------------------------
# Repository URL (where docker-compose.yml and .env.example are hosted)
readonly REPO_URL="https://github.com/Digitalweb-ir/DigitalNetworkDNS"
readonly REPO_BRANCH="main"
readonly REPO_RAW_BASE="https://raw.githubusercontent.com/Digitalweb-ir/DigitalNetworkDNS/${REPO_BRANCH}/"
readonly ESSL_INSTALL_URL="https://raw.githubusercontent.com/erfjab/ESSL/master/essl.sh"

# Docker installation script URL (from the configured repository; keep unchanged per deployment policy).
readonly DOCKER_INSTALL_SCRIPT_URL="https://github.com/erfanask-dev/docker-script/raw/main/get-docker.sh"

# Installation paths
INSTALL_DIR="${INSTALL_DIR:-/opt/digitaldns}"
DATA_DIR="${DATA_DIR:-/var/lib/digitaldns}"
readonly BINARY_PATH="/usr/local/bin/digitaldns"

# Required packages for the installer
readonly REQUIRED_PACKAGES=("curl" "wget" "jq" "openssl" "gzip" "iproute2" "python3" "ca-certificates")

# Required environment variables to prompt during installation
# Format: "VAR_NAME|Description|Default_Value|Validation_Regex".
readonly REQUIRED_ENV_VARS=(
    "APP_DOMAIN|Web/API hostname (e.g., example.com)||^([a-zA-Z0-9-]+\\.)+[a-zA-Z]{2,}$"
    "DNS_PUBLIC_HOSTNAME|DNS hostname for DoT/DoH/DoQ (e.g., dns.example.com)||^([a-zA-Z0-9-]+\\.)+[a-zA-Z]{2,}$"
    "ESSL_EMAIL|Email used for ESSL certificate provisioning||^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+$"
    "DNS_ENABLE_DOT|Enable DNS over TLS (requires certificate)|false|^(true|false)$"
    "DNS_ENABLE_DOH|Enable DNS over HTTPS via Nginx SNI (requires certificate)|false|^(true|false)$"
    "DNS_ENABLE_DOQ|Enable DNS over QUIC (requires certificate)|false|^(true|false)$"
    "SMS_PROVIDER|SMS provider (console/melipayamak)|console|^(console|melipayamak)$"
    "DJANGO_SECRET_KEY|Django secret key (leave empty to auto-generate)||^(.{50,})?$"
    "POSTGRES_PASSWORD|PostgreSQL password (leave empty to auto-generate)||^(.{16,})?$"
)

# Docker Compose project name
COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-digitaldns}"

# Data subdirectories
readonly DATA_SUBDIRS=("dns-dist/acl" "dns-dist/control" "postgres" "redis" "logs" "certs" "backups")

# ------------------------------------------------------------------
# COLOR & OUTPUT FUNCTIONS
# ------------------------------------------------------------------
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly MAGENTA='\033[0;35m'
readonly CYAN='\033[0;36m'
readonly WHITE='\033[1;37m'
readonly BOLD='\033[1m'
readonly DIM='\033[2m'
readonly NC='\033[0m' # No Color

# Print functions
print_info()    { echo -e "${BLUE}[INFO]${NC} $*"; }
print_success() { echo -e "${GREEN}[✓]${NC} $*"; }
print_warn()    { echo -e "${YELLOW}[!]${NC} $*"; }
print_error()   { echo -e "${RED}[✗]${NC} $*" >&2; }
print_debug()   { [[ "${DEBUG:-0}" == "1" ]] && echo -e "${DIM}[DEBUG]${NC} $*"; }
print_header()  { echo -e "\n${BOLD}${CYAN}=== $* ===${NC}\n"; }
print_step()    { echo -e "${MAGENTA}▶${NC} $*"; }

# Prompt functions
prompt_yes_no() {
    local prompt="$1"
    local default="${2:-N}"
    local reply

    if [[ "$default" =~ ^[Yy]$ ]]; then
        prompt="$prompt [Y/n]: "
    else
        prompt="$prompt [y/N]: "
    fi

    read -r -p "$(echo -e "${CYAN}$prompt${NC}")" reply
    reply="${reply:-$default}"
    [[ "$reply" =~ ^[Yy]$ ]]
}

prompt_input() {
    local prompt="$1"
    local default="$2"
    local validation_regex="$3"
    local value

    while true; do
        if [[ -n "$default" ]]; then
            read -r -p "$(echo -e "${CYAN}$prompt [$default]: ${NC}")" value
            value="${value:-$default}"
        else
            read -r -p "$(echo -e "${CYAN}$prompt: ${NC}")" value
        fi

        if [[ -n "$validation_regex" && ! "$value" =~ $validation_regex ]]; then
            print_error "Invalid input. Please try again."
            continue
        fi

        echo "$value"
        return 0
    done
}

prompt_password() {
    local prompt="$1"
    local value
    local confirm

    while true; do
        read -r -s -p "$(echo -e "${CYAN}$prompt: ${NC}")" value
        echo
        if [[ -z "$value" ]]; then
            echo ""
            return 0
        fi
        read -r -s -p "$(echo -e "${CYAN}Confirm $prompt: ${NC}")" confirm
        echo
        if [[ "$value" == "$confirm" ]]; then
            echo "$value"
            return 0
        else
            print_error "Passwords do not match. Please try again."
        fi
    done
}

prompt_select() {
    local prompt="$1"
    shift
    local options=("$@")
    local choice

    echo -e "${CYAN}$prompt${NC}"
    for i in "${!options[@]}"; do
        echo -e "  ${GREEN}$((i+1)))${NC} ${options[i]}"
    done

    while true; do
        read -r -p "$(echo -e "${CYAN}Select [1-${#options[@]}]: ${NC}")" choice
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#options[@]} )); then
            echo "${options[$((choice-1))]}"
            return 0
        fi
        print_error "Invalid selection. Please try again."
    done
}

# ------------------------------------------------------------------
# SYSTEM DETECTION FUNCTIONS
# ------------------------------------------------------------------
detect_os() {
    if [[ -f /etc/os-release ]]; then
        source /etc/os-release
        OS_ID="$ID"
        OS_VERSION="$VERSION_ID"
        OS_NAME="$PRETTY_NAME"
    elif [[ -f /etc/lsb-release ]]; then
        source /etc/lsb-release
        OS_ID="${DISTRIB_ID,,}"
        OS_VERSION="$DISTRIB_RELEASE"
        OS_NAME="$DISTRIB_DESCRIPTION"
    elif [[ -f /etc/redhat-release ]]; then
        OS_ID="rhel"
        OS_VERSION=$(cat /etc/redhat-release | grep -oE '[0-9]+\.[0-9]+' | head -1)
        OS_NAME=$(cat /etc/redhat-release)
    else
        OS_ID="unknown"
        OS_VERSION="unknown"
        OS_NAME="Unknown Linux"
    fi

    print_debug "Detected OS: $OS_NAME ($OS_ID $OS_VERSION)"
}

detect_package_manager() {
    case "$OS_ID" in
        ubuntu|debian|linuxmint|pop|elementary|zorin)
            PKG_MANAGER="apt"
            PKG_INSTALL="apt-get install -y"
            PKG_UPDATE="apt-get update"
            PKG_CHECK="dpkg-query -W -f=\${Status}"
            ;;
        centos|rhel|rocky|almalinux|fedora)
            if command -v dnf &>/dev/null; then
                PKG_MANAGER="dnf"
                PKG_INSTALL="dnf install -y"
                PKG_UPDATE="dnf check-update || true"
                PKG_CHECK="rpm -q"
            else
                PKG_MANAGER="yum"
                PKG_INSTALL="yum install -y"
                PKG_UPDATE="yum check-update || true"
                PKG_CHECK="rpm -q"
            fi
            ;;
        opensuse*|sles)
            PKG_MANAGER="zypper"
            PKG_INSTALL="zypper install -y"
            PKG_UPDATE="zypper refresh"
            PKG_CHECK="rpm -q"
            ;;
        arch|manjaro|endeavouros|garuda)
            PKG_MANAGER="pacman"
            PKG_INSTALL="pacman -S --noconfirm"
            PKG_UPDATE="pacman -Sy"
            PKG_CHECK="pacman -Q"
            ;;
        alpine)
            PKG_MANAGER="apk"
            PKG_INSTALL="apk add"
            PKG_UPDATE="apk update"
            PKG_CHECK="apk info -e"
            ;;
        *)
            print_error "Unsupported distribution: $OS_ID"
            exit 1
            ;;
    esac

    print_debug "Package manager: $PKG_MANAGER"
}

check_sudo() {
    if [[ $EUID -ne 0 ]]; then
        print_error "This script must be run as root (use sudo)"
        print_info "Example: sudo $0 $*"
        exit 1
    fi
}

check_command() {
    command -v "$1" &>/dev/null
}

# ------------------------------------------------------------------
# PACKAGE MANAGEMENT FUNCTIONS
# ------------------------------------------------------------------
install_package() {
    local package="$1"

    print_step "Installing $package..."

    if $PKG_CHECK "$package" &>/dev/null; then
        print_success "$package is already installed"
        return 0
    fi

    if eval "$PKG_INSTALL $package"; then
        print_success "$package installed successfully"
        return 0
    else
        print_error "Failed to install $package"
        return 1
    fi
}

install_required_packages() {
    print_header "Installing Required Packages"

    eval "$PKG_UPDATE" &>/dev/null || true

    local failed=()
    for pkg in "${REQUIRED_PACKAGES[@]}"; do
        if ! install_package "$pkg"; then
            failed+=("$pkg")
        fi
    done

    if [[ ${#failed[@]} -gt 0 ]]; then
        print_error "Failed to install: ${failed[*]}"
        exit 1
    fi

    print_success "All required packages installed"
}

# ------------------------------------------------------------------
# DOCKER FUNCTIONS
# ------------------------------------------------------------------
check_docker() {
    if check_command docker && docker info &>/dev/null; then
        print_success "Docker is installed and running"
        return 0
    fi
    return 1
}

install_docker() {
    print_header "Installing Docker"

    if check_docker; then
        return 0
    fi

    local install_status=1
    if [[ -n "${DOCKER_MIRROR_INSTALL_COMMAND:-}" ]]; then
        print_info "Running the configured Docker mirror install command."
        if bash -lc "$DOCKER_MIRROR_INSTALL_COMMAND"; then
            install_status=0
        fi
    else
        print_info "Using the configured Docker installer repository: $DOCKER_INSTALL_SCRIPT_URL"
        local docker_script
        docker_script=$(mktemp /tmp/digitaldns-docker-install.XXXXXX)
        if download_file "$DOCKER_INSTALL_SCRIPT_URL" "$docker_script" "Docker install script"; then
            if bash -n "$docker_script" && bash "$docker_script"; then
                install_status=0
            fi
        fi
        rm -f "$docker_script"
    fi

    if [[ $install_status -ne 0 ]]; then
        print_error "Docker installation failed. No project services were started."
        return 1
    fi

    if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now docker >/dev/null 2>&1 || true
    fi

    if check_docker; then
        return 0
    fi

    print_error "Docker was installed but the daemon is not ready. Start Docker and retry."
    return 1
}

check_docker_compose() {
    if docker compose version &>/dev/null; then
        print_success "Docker Compose (v2 plugin) is available"
        return 0
    fi
    return 1
}

# ------------------------------------------------------------------
# SYSTEM CONFIGURATION FUNCTIONS
# ------------------------------------------------------------------
disable_systemd_resolved() {
    print_header "Checking port 53 ownership"
    print_warn "systemd-resolved is not modified automatically; disabling it can break host DNS."

    if ! command -v systemctl >/dev/null 2>&1; then
        print_info "systemctl is unavailable; skipping systemd-resolved check."
        return 0
    fi

    if systemctl is-active --quiet systemd-resolved; then
        print_warn "systemd-resolved is listening on the host. Docker may fail to publish DNS port 53."
        if ! prompt_yes_no "Stop systemd-resolved now? This changes host DNS resolution." "N"; then
            print_error "Port 53 conflict was not resolved. Stop systemd-resolved manually and rerun installation."
            exit 1
        fi
        print_step "Stopping and disabling systemd-resolved..."
        systemctl stop systemd-resolved
        systemctl disable systemd-resolved

        # Remove the symlink and restore /etc/resolv.conf
        if [[ -L /etc/resolv.conf ]]; then
            rm -f /etc/resolv.conf
        fi

        # Create a basic resolv.conf with public DNS servers
        cat > /etc/resolv.conf << 'EOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
EOF

        print_success "systemd-resolved disabled and resolv.conf updated"
    else
        print_info "systemd-resolved is already inactive"
    fi
}

# ------------------------------------------------------------------
# FILE & DIRECTORY FUNCTIONS
# ------------------------------------------------------------------
create_directories() {
    print_header "Creating Directories"

    # Create install directory
    mkdir -p "$INSTALL_DIR"
    print_success "Created $INSTALL_DIR"

    # Create data directory with subdirectories
    mkdir -p "$DATA_DIR"
    for subdir in "${DATA_SUBDIRS[@]}"; do
        mkdir -p "$DATA_DIR/$subdir"
    done

    # Create log subdirectories for each service
    mkdir -p "$DATA_DIR/logs/backend"
    mkdir -p "$DATA_DIR/logs/worker"
    mkdir -p "$DATA_DIR/logs/scheduler"
    mkdir -p "$DATA_DIR/logs/nginx"  # Nginx access and error logs
    mkdir -p "$DATA_DIR/secrets"
    chmod 0700 "$DATA_DIR/secrets"
    if [[ ! -s "$DATA_DIR/secrets/dnsdist-console.key" ]]; then
        umask 077
        openssl rand -base64 32 > "$DATA_DIR/secrets/dnsdist-console.key"
    fi
    chmod 0700 "$DATA_DIR/secrets"
    chown root:root "$DATA_DIR/secrets"
    chmod 0440 "$DATA_DIR/secrets/dnsdist-console.key"
    chown root:"${DNSDIST_SHARED_GROUP_ID:-953}" "$DATA_DIR/secrets/dnsdist-console.key"

    print_success "Created $DATA_DIR with subdirectories: ${DATA_SUBDIRS[*]} plus secrets"
    print_success "Created log subdirectories: backend, worker, scheduler, nginx"

    # ACL/control are shared only by worker and dnsdist through the dnsdist group.
    local dnsdist_gid="${DNSDIST_SHARED_GROUP_ID:-953}"
    local acl_file="$DATA_DIR/dns-dist/acl/allow-from.txt"
    if [[ ! -f "$acl_file" ]]; then
        printf '# DigitalDNS generated subscriber ACL; empty means deny all.\n' > "$acl_file"
    fi
    chown -R root:"$dnsdist_gid" "$DATA_DIR/dns-dist" 2>/dev/null || true
    chmod 2770 "$DATA_DIR/dns-dist/acl" "$DATA_DIR/dns-dist/control"
    chmod 0660 "$acl_file"

    # Other persistent data ownership.
    chown -R 999:999 "$DATA_DIR/postgres" 2>/dev/null || true
    chown -R 999:999 "$DATA_DIR/redis" 2>/dev/null || true
    chown -R 1000:1000 "$DATA_DIR/logs" 2>/dev/null || true
}

download_file() {
    local url="$1"
    local output="$2"
    local description="$3"
    local max_retries=3
    local retry_delay=2

    print_step "Downloading $description..."

    for attempt in $(seq 1 $max_retries); do
        if curl -fsSL --connect-timeout 10 --max-time 30 "$url" -o "$output"; then
            print_success "Downloaded $description"
            return 0
        else
            print_warn "Download attempt $attempt/$max_retries failed for $description"
            if [[ $attempt -lt $max_retries ]]; then
                print_info "Retrying in $retry_delay seconds..."
                sleep $retry_delay
            fi
        fi
    done

    print_error "Failed to download $description from $url after $max_retries attempts"
    return 1
}

download_project_files() {
    print_header "Downloading Project Files"

    # Use | as delimiter to avoid conflicts with https:// URLs
    local files=(
        "docker-compose.yml|${REPO_RAW_BASE}docker-compose.yml|Docker Compose file"
        ".env.example|${REPO_RAW_BASE}.env.example|Environment example file"
        "init.sql|${REPO_RAW_BASE}init.sql|PostgreSQL init script"
    )

    for entry in "${files[@]}"; do
        IFS='|' read -r local_path remote_url description <<< "$entry"

        # Create parent directory if needed
        local parent_dir="$(dirname "$INSTALL_DIR/$local_path")"
        mkdir -p "$parent_dir"

        # Debug: print the URL being used
        print_info "Downloading $description from: $remote_url"

        download_file "$remote_url" "$INSTALL_DIR/$local_path" "$description" || exit 1
    done

    print_success "All project files downloaded"
}

# ------------------------------------------------------------------
# ENVIRONMENT CONFIGURATION
# ------------------------------------------------------------------
generate_random_string() {
    local length="${1:-32}"
    openssl rand -hex "$length" | cut -c1-$length
}

configure_essl_and_certificates() {
    print_header "Installing ESSL and Provisioning Certificates"

    local essl_script="/tmp/digitaldns-essl.sh"
    print_step "Downloading ESSL from the official repository..."
    download_file "$ESSL_INSTALL_URL" "$essl_script" "ESSL certificate helper" || exit 1
    chmod 0755 "$essl_script"

    if ! bash -n "$essl_script"; then
        print_error "Downloaded ESSL script failed shell syntax validation"
        rm -f "$essl_script"
        exit 1
    fi

    print_step "Installing ESSL command..."
    if ! bash "$essl_script" --install; then
        print_error "ESSL installation failed"
        rm -f "$essl_script"
        exit 1
    fi
    rm -f "$essl_script"

    if ! command -v essl >/dev/null 2>&1; then
        print_error "ESSL command is not available after installation"
        exit 1
    fi

    local app_domain dns_hostname essl_email cert_root
    app_domain=$(grep '^APP_DOMAIN=' "$INSTALL_DIR/.env" | cut -d'=' -f2-)
    dns_hostname=$(grep '^DNS_PUBLIC_HOSTNAME=' "$INSTALL_DIR/.env" | cut -d'=' -f2-)
    essl_email=$(grep '^ESSL_EMAIL=' "$INSTALL_DIR/.env" | cut -d'=' -f2-)
    cert_root="$DATA_DIR/certs"

    [[ -n "$app_domain" && -n "$dns_hostname" && -n "$essl_email" ]] || {
        print_error "APP_DOMAIN, DNS_PUBLIC_HOSTNAME and ESSL_EMAIL are required before certificates can be issued"
        exit 1
    }

    local domains=("$app_domain")
    [[ "$dns_hostname" != "$app_domain" ]] && domains+=("$dns_hostname")

    local domain
    for domain in "${domains[@]}"; do
        print_step "Obtaining certificate for $domain into $cert_root/$domain..."
        if ! essl "$essl_email" "$domain" "$cert_root"; then
            print_error "ESSL failed for $domain"
            exit 1
        fi
        if [[ ! -r "$cert_root/$domain/fullchain.pem" || ! -r "$cert_root/$domain/privkey.pem" ]]; then
            print_error "ESSL did not create both certificate files for $domain"
            exit 1
        fi
        chmod 0755 "$cert_root/$domain"
        chmod 0644 "$cert_root/$domain/fullchain.pem"
        chown root:"${DNSDIST_SHARED_GROUP_ID:-953}" "$cert_root/$domain/privkey.pem" 2>/dev/null || true
        chmod 0640 "$cert_root/$domain/privkey.pem"
        print_success "Certificate ready: $cert_root/$domain"
    done
}

configure_environment() {
    print_header "Configuring Environment"

    local env_file="$INSTALL_DIR/.env"
    local example_file="$INSTALL_DIR/.env.example"

    if [[ ! -f "$example_file" ]]; then
        print_error ".env.example not found at $example_file"
        exit 1
    fi

    # Never overwrite an existing production .env without explicit confirmation.
    if [[ -f "$env_file" ]]; then
        print_warn "Existing configuration found: $env_file"
        if ! prompt_yes_no "Overwrite this configuration? Existing secrets will be preserved only if you cancel." "N"; then
            print_info "Keeping existing configuration."
            return 0
        fi
        cp "$env_file" "$env_file.bak.$(date +%Y%m%d_%H%M%S)"
    fi
    cp "$example_file" "$env_file"

    # Update COMPOSE_PROJECT_NAME
    sed -i "s/^COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=$COMPOSE_PROJECT_NAME/" "$env_file"

    # Update INSTALL_DIR and DATA_DIR
    sed -i "s|^INSTALL_DIR=.*|INSTALL_DIR=$INSTALL_DIR|" "$env_file"
    sed -i "s|^DATA_DIR=.*|DATA_DIR=$DATA_DIR|" "$env_file"

    # Prompt for required variables
    print_info "Please provide the following configuration values:"
    echo

    local env_updates=()

    for var_def in "${REQUIRED_ENV_VARS[@]}"; do
        IFS='|' read -r var_name description default_value validation_regex <<< "$var_def"

        local current_value
        current_value=$(grep "^$var_name=" "$env_file" | cut -d'=' -f2-)

        local value
        if [[ "$var_name" == "DJANGO_SECRET_KEY" || "$var_name" == "POSTGRES_PASSWORD" ]]; then
            # Auto-generate if empty
            if [[ -z "$current_value" || "$current_value" == "replace-with-a-long-random-secret" || "$current_value" == "change-me" ]]; then
                value=$(generate_random_string 64)
                print_info "Auto-generated $var_name"
            else
                value="$current_value"
            fi
        else
            # Prompt user
            value=$(prompt_input "$description" "$current_value" "$validation_regex")
        fi

        # Update .env file
        sed -i "s|^$var_name=.*|$var_name=$value|" "$env_file"
        env_updates+=("$var_name")
    done

    # Set proper permissions
    chmod 600 "$env_file"
    chown root:root "$env_file"

    print_success "Environment configured at $env_file"
    print_info "Updated variables: ${env_updates[*]}"
}

# ------------------------------------------------------------------
# INSTALLATION FUNCTIONS
# ------------------------------------------------------------------
check_existing_installation() {
    if [[ -d "$INSTALL_DIR" && -f "$INSTALL_DIR/.env" ]]; then
        print_warn "DigitalDNS is already installed at $INSTALL_DIR"
        if prompt_yes_no "Do you want to overwrite the existing installation?" "N"; then
            print_info "Proceeding with overwrite..."
            return 0
        else
            print_info "Installation cancelled by user"
            exit 0
        fi
    fi
    return 0
}

install_script() {
    print_header "Installing Management Script"

    local script_dest="$BINARY_PATH"

    # Check if digitaldns command already exists
    if command -v digitaldns &>/dev/null; then
        print_info "digitaldns command already exists, updating..."
    else
        print_info "digitaldns command not found, installing..."
    fi

    # Download the digitaldns.sh from GitHub repo root
    local temp_script="/tmp/digitaldns-install.sh"
    if curl -fsSL "${REPO_RAW_BASE}digitaldns.sh" -o "$temp_script"; then
        # Remove .sh extension and install to /usr/local/bin/digitaldns
        cp "$temp_script" "$BINARY_PATH"
        chmod +x "$BINARY_PATH"
        rm -f "$temp_script"
        print_success "Management script installed at $BINARY_PATH"
        print_info "You can now run 'digitaldns' from anywhere"
    else
        print_error "Failed to download management script from GitHub"
        exit 1
    fi
}

run_install() {
    print_header "DigitalDNS Installation"

    # Check sudo
    check_sudo "$@"

    # Detect OS and package manager
    detect_os
    detect_package_manager

    # Check existing installation
    check_existing_installation

    # Install required packages
    install_required_packages

    # Check host DNS ownership before publishing port 53.
    disable_systemd_resolved

    # Check/Install Docker
    if ! check_docker; then
        print_warn "Docker not found. Installing..."
        install_docker || exit 1
    fi

    # Check Docker Compose
    if ! check_docker_compose; then
        print_error "Docker Compose v2 plugin not found. Please install Docker with Compose plugin."
        exit 1
    fi

    # Create directories
    create_directories

    # Download project files
    download_project_files

    # Configure environment
    configure_environment

    # Install ESSL and create certificates for APP_DOMAIN and DNS_PUBLIC_HOSTNAME
    configure_essl_and_certificates

    # Validate the rendered production Compose bundle before starting anything.
    if ! run_compose config --quiet; then
        print_error "Rendered Docker Compose configuration is invalid; services were not started."
        exit 1
    fi

    # Validate the rendered production Compose bundle before starting anything.
    if ! run_compose config --quiet; then
        print_error "Rendered Docker Compose configuration is invalid; services were not started."
        exit 1
    fi

    # Install management script
    install_script

    print_header "Installation Complete!"
    print_success "DigitalDNS has been installed successfully"
    print_info "Install directory: $INSTALL_DIR"
    print_info "Data directory: $DATA_DIR"
    print_info "Config file: $INSTALL_DIR/.env"
    echo
    print_info "Starting services..."
    cmd_up
    print_info "Installation complete! Access the web UI at your configured domain."
}

# ------------------------------------------------------------------
# DOCKER COMPOSE OPERATIONS
# ------------------------------------------------------------------
get_compose_file() {
    echo "$INSTALL_DIR/docker-compose.yml"
}

run_compose() {
    local compose_file
    compose_file=$(get_compose_file)

    if [[ ! -f "$compose_file" ]]; then
        print_error "Docker Compose file not found at $compose_file"
        print_error "Run 'digitaldns install' first"
        exit 1
    fi

    cd "$INSTALL_DIR"

    # Load environment variables
    if [[ -f "$INSTALL_DIR/.env" ]]; then
        set -a
        source "$INSTALL_DIR/.env"
        set +a
    fi

    docker compose -f "$compose_file" "$@"
}

wait_for_services() {
    local timeout="${1:-180}"
    local deadline=$((SECONDS + timeout))
    local output line service state health all_ready
    local required=(nginx frontend backend worker scheduler postgres redis dns-recursor dnsdist)

    print_step "Waiting for service health (timeout: ${timeout}s)..."
    while (( SECONDS < deadline )); do
        output=$(run_compose ps --format '{{.Service}}|{{.State}}|{{.Health}}' 2>/dev/null || true)
        all_ready=true
        for service in "${required[@]}"; do
            line=$(printf '%s\n' "$output" | grep "^${service}|" | head -n 1 || true)
            if [[ -z "$line" ]]; then
                all_ready=false
                continue
            fi
            IFS='|' read -r _ state health <<< "$line"
            if [[ "$state" != "running" || "$health" != "healthy" ]]; then
                all_ready=false
            fi
        done
        if [[ "$all_ready" == true ]]; then
            print_success "All services are healthy"
            return 0
        fi
        sleep 3
    done

    print_error "Timed out waiting for all services to become healthy"
    run_compose ps || true
    return 1
}

cmd_up() {
    print_header "Starting DigitalDNS Services"
    run_compose up -d --remove-orphans
    wait_for_services 180
    print_success "Services started"
}

cmd_down() {
    print_header "Stopping DigitalDNS Services"
    run_compose down
    print_success "Services stopped"
}

cmd_restart() {
    print_header "Restarting DigitalDNS Services"
    run_compose down
    run_compose up -d
    print_success "Services restarted"
}

cmd_logs() {
    run_compose logs -f "$@"
}

cmd_status() {
    print_header "DigitalDNS Service Status"
    run_compose ps
}

# ------------------------------------------------------------------
# DJANGO CLI - Run Django management commands
# ------------------------------------------------------------------
cmd_cli() {
    if [[ $# -lt 1 ]]; then
        print_error "Usage: digitaldns cli <command> [args...]"
        print_info "Example: digitaldns cli createsuperuser"
        print_info "Example: digitaldns cli migrate"
        print_info "Example: digitaldns cli shell"
        exit 1
    fi

    if [[ ! -f "$INSTALL_DIR/.env" ]]; then
        print_error "DigitalDNS not installed. Run 'digitaldns install' first."
        exit 1
    fi

    # Check if backend service is running
    if ! run_compose ps --services --filter "status=running" | grep -q "^backend$"; then
        print_warn "Backend service is not running. Starting it temporarily..."
        run_compose up -d backend
        # Wait a bit for it to be ready
        sleep 5
    fi

    print_info "Running Django management command: $*"
    run_compose exec backend python manage.py "$@"
}

cmd_pull() {
    print_header "Pulling Latest Images"
    run_compose pull
    print_success "Images pulled"
}

cmd_build() {
    print_header "Building Images from Source"
    print_error "Production Compose uses prebuilt registry images and has no build contexts."
    print_info "Build and push each service image from its own source directory, then run: digitaldns pull"
    return 1
}

# ------------------------------------------------------------------
# UPDATE FUNCTION
# ------------------------------------------------------------------
cmd_update() {
    print_header "Updating DigitalDNS"

    if [[ ! -f "$INSTALL_DIR/.env" ]]; then
        print_error "DigitalDNS not installed. Run 'digitaldns install' first."
        exit 1
    fi

    # Load current config
    source "$INSTALL_DIR/.env"

    print_info "Current images:"
    run_compose images

    echo
    if prompt_yes_no "Pull latest images and restart services?" "Y"; then
        cmd_pull
        cmd_restart
        print_success "Update complete"

        print_info "Updated images:"
        run_compose images
    else
        print_info "Update cancelled"
    fi
}

# ------------------------------------------------------------------
# BACKUP & RESTORE
# ------------------------------------------------------------------
cmd_backup() {
    print_header "Creating Database Backup"

    if [[ ! -f "$INSTALL_DIR/.env" ]]; then
        print_error "DigitalDNS not installed"
        exit 1
    fi

    source "$INSTALL_DIR/.env"

    local backup_dir="$DATA_DIR/backups"
    local timestamp=$(date '+%Y%m%d_%H%M%S')
    local backup_file="$backup_dir/digitaldns_backup_$timestamp.sql.gz"

    mkdir -p "$backup_dir"

    print_step "Creating backup..."

    if run_compose exec -T postgres pg_dump --clean --if-exists --no-owner --no-privileges -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip > "$backup_file"; then
        print_success "Backup created: $backup_file"

        # Clean old backups (keep last 14 days)
        find "$backup_dir" -name "digitaldns_backup_*.sql.gz" -mtime +14 -delete 2>/dev/null
        print_info "Old backups cleaned (retention: 14 days)"
    else
        print_error "Backup failed"
        rm -f "$backup_file"
        exit 1
    fi
}

cmd_restore() {
    if [[ $# -lt 1 ]]; then
        print_error "Usage: digitaldns restore <backup_file>"
        exit 1
    fi

    local backup_file="$1"
    backup_file=$(readlink -f "$backup_file" 2>/dev/null || realpath "$backup_file" 2>/dev/null || echo "$backup_file")

    if [[ ! -f "$backup_file" ]]; then
        print_error "Backup file not found: $backup_file"
        exit 1
    fi

    print_warn "This will REPLACE the current database with the backup."
    if ! prompt_yes_no "Are you sure?" "N"; then
        print_info "Restore cancelled"
        exit 0
    fi

    print_header "Restoring Database"
    source "$INSTALL_DIR/.env"

    print_step "Restoring from $backup_file..."

    if gunzip -c "$backup_file" | run_compose exec -T postgres psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"; then
        print_success "Database restored successfully"
    else
        print_error "Restore failed"
        exit 1
    fi
}

# ------------------------------------------------------------------
# DESTROY FUNCTION
# ------------------------------------------------------------------
cmd_destroy() {
    print_header "DESTRUCTIVE: Remove All DigitalDNS Data"

    print_error "!!! THIS WILL REMOVE EVERYTHING !!!"
    print_error "  - All containers"
    print_error "  - All volumes (database, Redis, DNS data)"
    print_error "  - All configuration"
    print_error "  - All backups"
    echo

    if ! prompt_yes_no "Type 'DESTROY' to confirm" "N"; then
        print_info "Destroy cancelled"
        exit 0
    fi

    # Create backup first
    if [[ -f "$INSTALL_DIR/.env" ]]; then
        print_info "Creating final backup before destruction..."
        cmd_backup || true
    fi

    print_step "Stopping and removing containers..."
    run_compose down -v --remove-orphans 2>/dev/null || true

    print_step "Removing install directory..."
    rm -rf "$INSTALL_DIR" 2>/dev/null || true

    print_step "Removing management script..."
    rm -f "$BINARY_PATH" 2>/dev/null || true

    print_success "DigitalDNS completely removed"
}

# ------------------------------------------------------------------
# VERSION & HELP
# ------------------------------------------------------------------
cmd_version() {
    echo "DigitalDNS Manager v1.1.0"
    echo "Install directory: $INSTALL_DIR"
    echo "Data directory: $DATA_DIR"

    if [[ -f "$INSTALL_DIR/.env" ]]; then
        source "$INSTALL_DIR/.env"
        echo "Environment: ${APP_ENV:-unknown}"
        echo "Domain: ${APP_DOMAIN:-not configured}"
    else
        echo "Status: Not installed"
    fi
}

show_help() {
    cat << EOF
${BOLD}${CYAN}DigitalDNS Manager${NC} - Complete installation and management CLI

${BOLD}USAGE:${NC}
    digitaldns <command> [options]

${BOLD}COMMANDS:${NC}
    ${GREEN}install${NC}        Full installation (requires sudo)
    ${GREEN}up${NC}             Start all services
    ${GREEN}down${NC}           Stop all services
    ${GREEN}restart${NC}        Restart all services (down + up)
    ${GREEN}status${NC}         Show service status
    ${GREEN}logs${NC} [service] Show logs (all or specific service)
    ${GREEN}pull${NC}           Pull latest Docker images
    ${GREEN}build${NC}          Build images from source
    ${GREEN}update${NC}         Update to latest images and restart
    ${GREEN}backup${NC}         Create database backup
    ${GREEN}restore${NC} <file> Restore from backup file
    ${GREEN}destroy${NC}        DESTRUCTIVE: Remove all data
    ${GREEN}version${NC}        Show version and status
    ${GREEN}cli${NC} <cmd>      Run Django management command (e.g., createsuperuser, migrate)
    ${GREEN}help${NC}           Show this help

${BOLD}EXAMPLES:${NC}
    sudo digitaldns install
    digitaldns up
    digitaldns logs backend
    digitaldns backup
    digitaldns restore /var/lib/digitaldns/backups/backup_20250115.sql.gz
    digitaldns update
    digitaldns cli createsuperuser
    digitaldns cli migrate
    digitaldns cli shell

${BOLD}FILES:${NC}
    Install dir:    $INSTALL_DIR
    Data dir:       $DATA_DIR
    Config file:    $INSTALL_DIR/.env
    Compose file:   $INSTALL_DIR/docker-compose.yml
    Script:         $BINARY_PATH

${BOLD}REPOSITORY:${NC}
    $REPO_URL

EOF
}

# ------------------------------------------------------------------
# MAIN ENTRY POINT
# ------------------------------------------------------------------
main() {
    case "${1:-help}" in
        install)
            run_install "$@"
            ;;
        up)
            cmd_up
            ;;
        down)
            cmd_down
            ;;
        restart)
            cmd_restart
            ;;
        status)
            cmd_status
            ;;
        logs)
            shift
            cmd_logs "$@"
            ;;
        pull)
            cmd_pull
            ;;
        build)
            cmd_build
            ;;
        update)
            cmd_update
            ;;
        backup)
            cmd_backup
            ;;
        restore)
            shift
            cmd_restore "$@"
            ;;
        destroy)
            cmd_destroy
            ;;
        version)
            cmd_version
            ;;
        cli)
            shift
            cmd_cli "$@"
            ;;
        help|--help|-h)
            show_help
            ;;
        *)
            print_error "Unknown command: $1"
            show_help
            exit 1
            ;;
    esac
}

# Run main with all arguments
main "$@"