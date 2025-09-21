#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YAML_TO_TFVARS="$SCRIPT_DIR/yaml-to-tfvars.sh"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

passed_tests=0
failed_tests=0

log_info() {
    echo -e "${YELLOW}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[PASS]${NC} $1"
    ((passed_tests++)) || true
}

log_error() {
    echo -e "${RED}[FAIL]${NC} $1"
    ((failed_tests++))
}

# Check if yq is available
check_dependencies() {
    if ! command -v yq >/dev/null 2>&1; then
        log_error "yq is required but not installed. Install it with: brew install yq"
        exit 1
    fi
}

# Extract value from tfvars file
get_tfvars_value() {
    local file="$1"
    local key="$2"

    # Simple regex to extract values from tfvars
    # This handles strings, numbers, booleans, and basic structures
    grep "^${key} = " "$file" | sed "s/^${key} = //" | sed 's/^"//' | sed 's/"$//'
}

# Compare YAML and tfvars values for simple types
compare_simple_value() {
    local yaml_file="$1"
    local tfvars_file="$2"
    local key="$3"
    local test_name="$4"

    local yaml_value
    local tfvars_value

    yaml_value=$(yq eval ".${key}" "$yaml_file" 2>/dev/null || echo "")
    tfvars_value=$(get_tfvars_value "$tfvars_file" "$key")

    # Handle different data types
    local yaml_type
    yaml_type=$(yq eval ".${key} | type" "$yaml_file" 2>/dev/null || echo "")

    case $yaml_type in
        "!!str")
            if [[ "$yaml_value" == "$tfvars_value" ]]; then
                log_success "$test_name: String value '$key' matches"
            else
                log_error "$test_name: String value '$key' mismatch. YAML: '$yaml_value', tfvars: '$tfvars_value'"
            fi
            ;;
        "!!int"|"!!float")
            if [[ "$yaml_value" == "$tfvars_value" ]]; then
                log_success "$test_name: Numeric value '$key' matches"
            else
                log_error "$test_name: Numeric value '$key' mismatch. YAML: '$yaml_value', tfvars: '$tfvars_value'"
            fi
            ;;
        "!!bool")
            if [[ "$yaml_value" == "$tfvars_value" ]]; then
                log_success "$test_name: Boolean value '$key' matches"
            else
                log_error "$test_name: Boolean value '$key' mismatch. YAML: '$yaml_value', tfvars: '$tfvars_value'"
            fi
            ;;
        *)
            log_error "$test_name: Unknown type '$yaml_type' for key '$key'"
            ;;
    esac
}

# Test array conversion
test_array_conversion() {
    local yaml_file="$1"
    local tfvars_file="$2"
    local key="$3"
    local test_name="$4"

    # Get array from YAML
    local yaml_array_items
    yaml_array_items=$(yq eval ".${key}[]" "$yaml_file" 2>/dev/null || echo "")

    # Get array from tfvars (extract content between [ and ])
    local tfvars_line
    tfvars_line=$(grep "^${key} = \[" "$tfvars_file" | sed "s/^${key} = \[//" | sed 's/\]$//')

    # Count items in both arrays
    local yaml_count
    local tfvars_count
    yaml_count=$(echo "$yaml_array_items" | wc -l | tr -d ' ')
    tfvars_count=$(echo "$tfvars_line" | grep -o ',' | wc -l | tr -d ' ')
    tfvars_count=$((tfvars_count + 1))

    if [[ $yaml_count -eq $tfvars_count ]]; then
        log_success "$test_name: Array '$key' has correct length ($yaml_count items)"
    else
        log_error "$test_name: Array '$key' length mismatch. YAML: $yaml_count, tfvars: $tfvars_count"
    fi
}

# Test object structure
test_object_structure() {
    local yaml_file="$1"
    local tfvars_file="$2"
    local key="$3"
    local test_name="$4"

    # Check if object exists in tfvars
    if grep -q "^${key} = {" "$tfvars_file"; then
        log_success "$test_name: Object '$key' structure preserved"

        # Get keys from YAML object
        local yaml_keys
        yaml_keys=$(yq eval ".${key} | keys | .[]" "$yaml_file" 2>/dev/null || echo "")

        # Check if each key exists in tfvars
        while IFS= read -r subkey; do
            if [[ -n $subkey ]]; then
                if grep -q "  ${subkey} = " "$tfvars_file"; then
                    log_success "$test_name: Object key '${key}.${subkey}' exists"
                else
                    log_error "$test_name: Object key '${key}.${subkey}' missing"
                fi
            fi
        done <<< "$yaml_keys"
    else
        log_error "$test_name: Object '$key' not found in tfvars"
    fi
}

# Run basic conversion test
test_basic_conversion() {
    local test_name="Basic Conversion"
    log_info "Running $test_name test..."

    local temp_output
    temp_output=$(mktemp)

    if "$YAML_TO_TFVARS" sample-config.yaml "$temp_output" 2>/dev/null; then
        log_success "$test_name: Conversion completed without errors"

        # Test simple values
        compare_simple_value "sample-config.yaml" "$temp_output" "environment" "$test_name"
        compare_simple_value "sample-config.yaml" "$temp_output" "region" "$test_name"
        compare_simple_value "sample-config.yaml" "$temp_output" "instance_count" "$test_name"
        compare_simple_value "sample-config.yaml" "$temp_output" "enable_monitoring" "$test_name"
        compare_simple_value "sample-config.yaml" "$temp_output" "backup_retention_days" "$test_name"

        # Test arrays
        test_array_conversion "sample-config.yaml" "$temp_output" "instance_types" "$test_name"

        # Test objects
        test_object_structure "sample-config.yaml" "$temp_output" "tags" "$test_name"
        test_object_structure "sample-config.yaml" "$temp_output" "database" "$test_name"
        test_object_structure "sample-config.yaml" "$temp_output" "network" "$test_name"

    else
        log_error "$test_name: Conversion failed"
    fi

    rm -f "$temp_output"
}

# Test flatten mode
test_flatten_mode() {
    local test_name="Flatten Mode"
    log_info "Running $test_name test..."

    local temp_output
    temp_output=$(mktemp)

    if "$YAML_TO_TFVARS" -f sample-config.yaml "$temp_output" 2>/dev/null; then
        log_success "$test_name: Flatten conversion completed without errors"

        # Check that flattened keys exist
        if grep -q "^tags\.Environment = " "$temp_output"; then
            log_success "$test_name: Flattened key 'tags.Environment' exists"
        else
            log_error "$test_name: Flattened key 'tags.Environment' missing"
        fi

        if grep -q "^database\.engine = " "$temp_output"; then
            log_success "$test_name: Flattened key 'database.engine' exists"
        else
            log_error "$test_name: Flattened key 'database.engine' missing"
        fi

        if grep -q "^network\.subnets\.public = " "$temp_output"; then
            log_success "$test_name: Deeply nested flattened key 'network.subnets.public' exists"
        else
            log_error "$test_name: Deeply nested flattened key 'network.subnets.public' missing"
        fi

    else
        log_error "$test_name: Flatten conversion failed"
    fi

    rm -f "$temp_output"
}

# Test prefix mode
test_prefix_mode() {
    local test_name="Prefix Mode"
    log_info "Running $test_name test..."

    local temp_output
    temp_output=$(mktemp)

    if "$YAML_TO_TFVARS" -p "test_" sample-config.yaml "$temp_output" 2>/dev/null; then
        log_success "$test_name: Prefix conversion completed without errors"

        # Check that prefixed keys exist
        if grep -q "^test_environment = " "$temp_output"; then
            log_success "$test_name: Prefixed key 'test_environment' exists"
        else
            log_error "$test_name: Prefixed key 'test_environment' missing"
        fi

        if grep -q "^test_tags = " "$temp_output"; then
            log_success "$test_name: Prefixed key 'test_tags' exists"
        else
            log_error "$test_name: Prefixed key 'test_tags' missing"
        fi

    else
        log_error "$test_name: Prefix conversion failed"
    fi

    rm -f "$temp_output"
}

# Test error handling
test_error_handling() {
    local test_name="Error Handling"
    log_info "Running $test_name test..."

    # Test with non-existent file
    if ! "$YAML_TO_TFVARS" non-existent.yaml 2>/dev/null; then
        log_success "$test_name: Correctly handles non-existent input file"
    else
        log_error "$test_name: Should fail with non-existent input file"
    fi

    # Test with invalid YAML
    local temp_yaml
    temp_yaml=$(mktemp)
    echo "invalid: yaml: content: [unclosed" > "$temp_yaml"

    if ! "$YAML_TO_TFVARS" "$temp_yaml" 2>/dev/null; then
        log_success "$test_name: Correctly handles invalid YAML syntax"
    else
        log_error "$test_name: Should fail with invalid YAML syntax"
    fi

    rm -f "$temp_yaml"
}

# Test syntax validation
test_syntax_validation() {
    local test_name="Syntax Validation"
    log_info "Running $test_name test..."

    local temp_output
    temp_output=$(mktemp)

    "$YAML_TO_TFVARS" sample-config.yaml "$temp_output" 2>/dev/null

    # Check for proper tfvars syntax
    if grep -q '^[a-zA-Z_][a-zA-Z0-9_]* = ' "$temp_output"; then
        log_success "$test_name: Generated tfvars has valid variable syntax"
    else
        log_error "$test_name: Generated tfvars has invalid variable syntax"
    fi

    # Check for proper string quoting
    if grep -q '^environment = "production"' "$temp_output"; then
        log_success "$test_name: Strings are properly quoted"
    else
        log_error "$test_name: Strings are not properly quoted"
    fi

    # Check for proper boolean handling
    if grep -q '^enable_monitoring = true' "$temp_output"; then
        log_success "$test_name: Booleans are unquoted"
    else
        log_error "$test_name: Booleans should be unquoted"
    fi

    rm -f "$temp_output"
}

# Main test runner
main() {
    echo "Starting YAML to tfvars conversion tests..."
    echo "============================================="

    check_dependencies

    # Run all tests
    test_basic_conversion
    test_flatten_mode
    test_prefix_mode
    test_error_handling
    test_syntax_validation

    echo ""
    echo "============================================="
    echo "Test Results:"
    echo "  Passed: $passed_tests"
    echo "  Failed: $failed_tests"
    echo "  Total:  $((passed_tests + failed_tests))"

    if [[ $failed_tests -eq 0 ]]; then
        echo -e "${GREEN}All tests passed!${NC}"
        exit 0
    else
        echo -e "${RED}Some tests failed.${NC}"
        exit 1
    fi
}

main "$@"
