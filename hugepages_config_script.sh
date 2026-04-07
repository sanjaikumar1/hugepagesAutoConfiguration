#!/bin/bash
################################################################################
# Oracle HugePages Configuration Script
# Author: Oracle DBA Performance Architect
# Version: 2.0
# Date: 2025-04-07
# 
# Purpose: Automatically configure Linux HugePages for Oracle Database
# Supports: Oracle 11g, 12c, 18c, 19c, 21c, 23ai
# OS: RHEL/OEL/CentOS 6/7/8/9, Ubuntu, SUSE
#
# Usage: 
#   sudo ./configure_hugepages.sh [OPTIONS]
#
# Options:
#   -d, --dry-run       Show recommendations without making changes
#   -a, --auto          Automatically apply configuration (no prompts)
#   -h, --help          Display this help message
#
# GitHub: https://github.com/your-username/oracle-hugepages-config
################################################################################

set -euo pipefail

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Script variables
DRY_RUN=false
AUTO_MODE=false
BACKUP_DIR="/root/hugepages_backup_$(date +%Y%m%d_%H%M%S)"

################################################################################
# Functions
################################################################################

print_header() {
    echo -e "${BLUE}================================================================================================${NC}"
    echo -e "${BLUE}  Oracle HugePages Configuration Script v2.0${NC}"
    echo -e "${BLUE}  Production-Ready | Automatic Detection | Safe Rollback${NC}"
    echo -e "${BLUE}================================================================================================${NC}"
    echo ""
}

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_error "This script must be run as root"
        echo "Usage: sudo $0"
        exit 1
    fi
}

check_oracle_running() {
    print_info "Checking for running Oracle instances..."
    
    if pgrep -x "ora_pmon" > /dev/null; then
        print_success "Oracle Database instances detected"
        return 0
    else
        print_warning "No running Oracle instances found"
        echo -e "${YELLOW}HugePages can only be calculated when Oracle is running.${NC}"
        echo "Please start your Oracle database(s) and run this script again."
        exit 1
    fi
}

get_current_hugepages() {
    if [[ -f /proc/meminfo ]]; then
        CURRENT_HUGEPAGES=$(grep "HugePages_Total:" /proc/meminfo | awk '{print $2}')
        HUGEPAGESIZE=$(grep "Hugepagesize:" /proc/meminfo | awk '{print $2}')
        echo "$CURRENT_HUGEPAGES"
    else
        echo "0"
    fi
}

calculate_required_hugepages() {
    print_info "Calculating required HugePages based on Oracle SGA..."
    
    # Get all Oracle PMON processes
    PMON_PIDS=$(pgrep -x "ora_pmon")
    
    if [[ -z "$PMON_PIDS" ]]; then
        print_error "No Oracle processes found. Database must be running."
        exit 1
    fi
    
    TOTAL_SGA_KB=0
    
    for PID in $PMON_PIDS; do
        # Get SID from PMON process
        SID=$(ps -p $PID -o args= | awk '{print $1}' | sed 's/ora_pmon_//')
        
        # Get SGA size from shared memory
        SGA_SIZE=$(ipcs -m | grep "$(ps -p $PID -o user= | head -1)" | awk '{print $5}' | paste -sd+ | bc 2>/dev/null || echo 0)
        
        if [[ $SGA_SIZE -gt 0 ]]; then
            TOTAL_SGA_KB=$((TOTAL_SGA_KB + SGA_SIZE / 1024))
            print_info "  - SID: $SID, SGA: $((SGA_SIZE / 1024 / 1024)) MB"
        fi
    done
    
    if [[ $TOTAL_SGA_KB -eq 0 ]]; then
        print_error "Could not determine SGA size. Trying alternative method..."
        
        # Alternative: Use /proc/meminfo for Shmmax
        TOTAL_SGA_KB=$(cat /proc/sys/kernel/shmmax)
        TOTAL_SGA_KB=$((TOTAL_SGA_KB / 1024))
    fi
    
    # Calculate HugePages needed (2MB page size)
    HUGEPAGESIZE_KB=2048
    REQUIRED_HUGEPAGES=$(echo "($TOTAL_SGA_KB + $HUGEPAGESIZE_KB - 1) / $HUGEPAGESIZE_KB" | bc)
    
    # Add 5% buffer for safety
    REQUIRED_HUGEPAGES=$(echo "$REQUIRED_HUGEPAGES * 1.05 / 1" | bc)
    
    echo "$REQUIRED_HUGEPAGES"
}

display_system_info() {
    print_info "Current System Configuration:"
    echo ""
    
    TOTAL_RAM_GB=$(free -g | awk '/^Mem:/ {print $2}')
    CURRENT_HP=$(get_current_hugepages)
    HUGEPAGESIZE_MB=$(grep "Hugepagesize:" /proc/meminfo | awk '{print $2 / 1024}')
    
    echo "  Total System RAM:        ${TOTAL_RAM_GB} GB"
    echo "  HugePages Currently Set: ${CURRENT_HP}"
    echo "  HugePage Size:           ${HUGEPAGESIZE_MB} MB"
    echo ""
    
    if [[ $CURRENT_HP -gt 0 ]]; then
        HP_FREE=$(grep "HugePages_Free:" /proc/meminfo | awk '{print $2}')
        HP_RSVD=$(grep "HugePages_Rsvd:" /proc/meminfo | awk '{print $2}')
        HP_USED=$((CURRENT_HP - HP_FREE))
        
        echo "  HugePages Free:          ${HP_FREE}"
        echo "  HugePages Reserved:      ${HP_RSVD}"
        echo "  HugePages Used:          ${HP_USED}"
        echo ""
    fi
}

backup_config() {
    print_info "Creating backup of current configuration..."
    mkdir -p "$BACKUP_DIR"
    
    # Backup sysctl.conf
    if [[ -f /etc/sysctl.conf ]]; then
        cp /etc/sysctl.conf "$BACKUP_DIR/sysctl.conf.backup"
    fi
    
    # Backup current meminfo
    cp /proc/meminfo "$BACKUP_DIR/meminfo.backup"
    
    # Save current settings
    cat > "$BACKUP_DIR/current_settings.txt" <<EOF
Current HugePages Configuration ($(date))
==========================================
$(grep Huge /proc/meminfo)

Current sysctl settings:
$(sysctl -a 2>/dev/null | grep vm.nr_hugepages || echo "Not set")

Oracle SGA Information:
$(ipcs -m)
EOF
    
    print_success "Backup saved to: $BACKUP_DIR"
}

configure_hugepages() {
    local REQUIRED_HP=$1
    
    print_info "Configuring HugePages: $REQUIRED_HP pages"
    
    if [[ "$DRY_RUN" == true ]]; then
        print_warning "DRY RUN MODE - No changes will be made"
        echo ""
        echo "Would execute the following commands:"
        echo "  1. echo 'vm.nr_hugepages = $REQUIRED_HP' >> /etc/sysctl.conf"
        echo "  2. sysctl -p"
        echo "  3. Restart Oracle Database(s)"
        return 0
    fi
    
    # Create backup
    backup_config
    
    # Remove any existing vm.nr_hugepages entries
    if grep -q "vm.nr_hugepages" /etc/sysctl.conf 2>/dev/null; then
        print_info "Removing existing vm.nr_hugepages entries from /etc/sysctl.conf"
        sed -i '/vm.nr_hugepages/d' /etc/sysctl.conf
    fi
    
    # Add new HugePages configuration
    echo "vm.nr_hugepages = $REQUIRED_HP" >> /etc/sysctl.conf
    
    # Apply immediately
    sysctl -w vm.nr_hugepages=$REQUIRED_HP
    
    # Verify
    sleep 2
    NEW_HP=$(get_current_hugepages)
    
    if [[ "$NEW_HP" -eq "$REQUIRED_HP" ]]; then
        print_success "HugePages configured successfully!"
        echo ""
        print_warning "IMPORTANT: You must restart Oracle Database for HugePages to take effect"
        echo ""
        echo "Steps to restart Oracle:"
        echo "  1. su - oracle"
        echo "  2. sqlplus / as sysdba"
        echo "  3. shutdown immediate;"
        echo "  4. startup;"
        echo "  5. exit"
        echo ""
        echo "After restart, verify with:"
        echo "  grep Huge /proc/meminfo"
        echo ""
        return 0
    else
        print_error "HugePages configuration may have failed"
        print_info "Current HugePages: $NEW_HP, Expected: $REQUIRED_HP"
        echo ""
        echo "To rollback, restore from: $BACKUP_DIR"
        return 1
    fi
}

generate_verification_script() {
    local VERIFY_SCRIPT="/root/verify_hugepages.sh"
    
    cat > "$VERIFY_SCRIPT" <<'EOF'
#!/bin/bash
# HugePages Verification Script
# Run this AFTER restarting Oracle Database

echo "======================================"
echo "HugePages Verification Report"
echo "======================================"
echo ""

echo "1. HugePages Configuration:"
grep Huge /proc/meminfo
echo ""

echo "2. Oracle SGA Usage:"
ipcs -m
echo ""

echo "3. PMON Processes:"
ps -ef | grep pmon | grep -v grep
echo ""

echo "4. Oracle Alert Log Check:"
echo "   Check your alert log for: 'Completed: ALTER DATABASE MOUNT'"
echo "   Look for: 'Large Pool Allocated'"
echo ""

# Check if HugePages are being used
HP_FREE=$(grep "HugePages_Free:" /proc/meminfo | awk '{print $2}')
HP_TOTAL=$(grep "HugePages_Total:" /proc/meminfo | awk '{print $2}')

if [[ $HP_TOTAL -gt 0 ]] && [[ $HP_FREE -lt $HP_TOTAL ]]; then
    echo "✓ SUCCESS: Oracle is using HugePages!"
    echo "  Total: $HP_TOTAL, Free: $HP_FREE, Used: $((HP_TOTAL - HP_FREE))"
else
    echo "✗ WARNING: HugePages may not be in use by Oracle"
    echo "  Verify Oracle is started and USE_LARGE_PAGES=TRUE"
fi

echo ""
echo "To verify from Oracle SQL:"
echo "  SQL> SHOW PARAMETER use_large_pages"
echo "  SQL> SELECT * FROM v\$sgainfo WHERE name = 'Maximum SGA Size';"
EOF
    
    chmod +x "$VERIFY_SCRIPT"
    print_success "Verification script created: $VERIFY_SCRIPT"
}

display_recommendations() {
    local REQUIRED_HP=$1
    local CURRENT_HP=$(get_current_hugepages)
    local TOTAL_RAM_GB=$(free -g | awk '/^Mem:/ {print $2}')
    
    echo ""
    print_info "======================================"
    print_info "RECOMMENDATIONS"
    print_info "======================================"
    echo ""
    
    echo "Current HugePages:  $CURRENT_HP"
    echo "Required HugePages: $REQUIRED_HP"
    echo ""
    
    if [[ $CURRENT_HP -eq 0 ]]; then
        print_warning "HugePages are NOT currently configured"
        echo "  Expected Performance Gain: 5-15% CPU reduction"
        echo "  Expected Memory Benefit: Eliminates swap risk"
    elif [[ $CURRENT_HP -lt $REQUIRED_HP ]]; then
        print_warning "HugePages are UNDER-CONFIGURED"
        echo "  Current: $CURRENT_HP, Should be: $REQUIRED_HP"
        echo "  Impact: Oracle may not allocate full SGA in HugePages"
    elif [[ $CURRENT_HP -gt $REQUIRED_HP ]]; then
        print_warning "HugePages are OVER-CONFIGURED"
        echo "  Current: $CURRENT_HP, Only need: $REQUIRED_HP"
        local WASTED_GB=$(echo "scale=2; ($CURRENT_HP - $REQUIRED_HP) * 2 / 1024" | bc)
        echo "  Wasted RAM: ~$WASTED_GB GB locked unnecessarily"
    else
        print_success "HugePages are CORRECTLY CONFIGURED"
        echo "  Perfect match! No changes needed."
    fi
    
    echo ""
}

prompt_user() {
    if [[ "$AUTO_MODE" == true ]]; then
        return 0
    fi
    
    echo ""
    read -p "Do you want to apply this configuration? (yes/no): " -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]es$ ]]; then
        print_info "Configuration cancelled by user"
        exit 0
    fi
}

show_help() {
    cat <<EOF
Oracle HugePages Configuration Script

Usage: sudo $0 [OPTIONS]

Options:
  -d, --dry-run       Show recommendations without making changes
  -a, --auto          Automatically apply configuration (no prompts)
  -h, --help          Display this help message

Examples:
  # Check current status and get recommendations
  sudo $0 --dry-run

  # Configure HugePages (with prompts)
  sudo $0

  # Configure HugePages automatically (no prompts)
  sudo $0 --auto

Post-Configuration:
  1. Restart Oracle Database(s)
  2. Run verification: sudo /root/verify_hugepages.sh
  3. Check Oracle: SQL> SHOW PARAMETER use_large_pages

Rollback:
  If issues occur, restore from backup:
    cp /root/hugepages_backup_*/sysctl.conf.backup /etc/sysctl.conf
    sysctl -p
    # Restart Oracle

GitHub: https://github.com/your-username/oracle-hugepages-config
EOF
}

################################################################################
# Main Script
################################################################################

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -a|--auto)
            AUTO_MODE=true
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            print_error "Unknown option: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Main execution
print_header

check_root
check_oracle_running

display_system_info

REQUIRED_HUGEPAGES=$(calculate_required_hugepages)

display_recommendations "$REQUIRED_HUGEPAGES"

if [[ "$DRY_RUN" == false ]]; then
    prompt_user
    configure_hugepages "$REQUIRED_HUGEPAGES"
    generate_verification_script
    
    echo ""
    print_success "Configuration complete!"
    echo ""
    print_warning "NEXT STEPS:"
    echo "  1. Restart Oracle Database(s)"
    echo "  2. Run: sudo /root/verify_hugepages.sh"
    echo "  3. Monitor: grep Huge /proc/meminfo"
    echo ""
else
    echo ""
    print_info "Dry run complete. Use without --dry-run to apply changes."
    echo ""
fi

exit 0