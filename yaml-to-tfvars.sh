#!/bin/bash

set -euo pipefail

SCRIPT_NAME=$(basename "$0")
VERSION="1.0.0"

usage() {
    cat << EOF
Usage: $SCRIPT_NAME [OPTIONS] <yaml-file> [output-file]

Convert YAML file to Terraform variables (.tfvars) format.

Arguments:
    yaml-file       Input YAML file to convert
    output-file     Output .tfvars file (optional, defaults to stdout)

Options:
    -h, --help      Show this help message
    -v, --version   Show version information
    -f, --flatten   Flatten nested objects with dot notation
    -p, --prefix    Add prefix to all variable names

Examples:
    $SCRIPT_NAME config.yaml
    $SCRIPT_NAME config.yaml variables.tfvars
    $SCRIPT_NAME -f config.yaml variables.tfvars
    $SCRIPT_NAME -p "env_" config.yaml

EOF
}

version() {
    echo "$SCRIPT_NAME version $VERSION"
}

error() {
    echo "Error: $1" >&2
    exit 1
}

check_dependencies() {
    if ! command -v yq >/dev/null 2>&1; then
        error "yq is required but not installed. Install it with: brew install yq (macOS) or see https://github.com/mikefarah/yq"
    fi
}

convert_value() {
    local value="$1"
    local type="$2"

    case $type in
        "!!str")
            # String values - quote them
            echo "\"$value\""
            ;;
        "!!int"|"!!float")
            # Numbers - no quotes
            echo "$value"
            ;;
        "!!bool")
            # Booleans - no quotes
            echo "$value"
            ;;
        "!!null")
            echo "null"
            ;;
        *)
            # Default to quoted string
            echo "\"$value\""
            ;;
    esac
}

process_array() {
    local path="$1"
    local prefix="$2"
    local output_file="$3"

    local length
    length=$(yq eval "${path} | length" "$input_file")

    local var_name="${path#.}"
    echo -n "${prefix}${var_name} = [" >> "$output_file"

    for ((i=0; i<length; i++)); do
        if [[ $i -gt 0 ]]; then
            echo -n ", " >> "$output_file"
        fi

        local item_value
        local item_type
        item_value=$(yq eval "${path}[$i]" "$input_file")
        item_type=$(yq eval "${path}[$i] | type" "$input_file")

        echo -n "$(convert_value "$item_value" "$item_type")" >> "$output_file"
    done

    echo "]" >> "$output_file"
}

process_object() {
    local path="$1"
    local prefix="$2"
    local output_file="$3"
    local flatten="$4"
    local indent="$5"

    local keys
    keys=$(yq eval "${path} | keys | .[]" "$input_file" 2>/dev/null || echo "")

    if [[ $flatten == true && $indent -eq 0 ]]; then
        # Flatten mode - use dot notation
        while IFS= read -r key; do
            if [[ -n $key ]]; then
                local key_path="${path}.${key}"
                local key_type
                key_type=$(yq eval "${key_path} | type" "$input_file")

                case $key_type in
                    "!!seq")
                        process_array "$key_path" "$prefix" "$output_file"
                        ;;
                    "!!map")
                        flatten_object "$key_path" "${prefix}${path#.}.${key}." "$output_file"
                        ;;
                    *)
                        local value
                        value=$(yq eval "$key_path" "$input_file")
                        echo "${prefix}${path#.}.${key} = $(convert_value "$value" "$key_type")" >> "$output_file"
                        ;;
                esac
            fi
        done <<< "$keys"
    else
        # Regular object mode
        local var_name
        if [[ $indent -eq 0 ]]; then
            var_name="${prefix}${path#.}"
        else
            var_name="${path#.}"
        fi

        echo "${var_name} = {" >> "$output_file"

        while IFS= read -r key; do
            if [[ -n $key ]]; then
                local key_path="${path}.${key}"
                local key_type
                key_type=$(yq eval "${key_path} | type" "$input_file")

                case $key_type in
                    "!!seq")
                        echo -n "  ${key} = [" >> "$output_file"
                        local length
                        length=$(yq eval "${key_path} | length" "$input_file")

                        for ((i=0; i<length; i++)); do
                            if [[ $i -gt 0 ]]; then
                                echo -n ", " >> "$output_file"
                            fi

                            local item_value
                            local item_type
                            item_value=$(yq eval "${key_path}[$i]" "$input_file")
                            item_type=$(yq eval "${key_path}[$i] | type" "$input_file")

                            echo -n "$(convert_value "$item_value" "$item_type")" >> "$output_file"
                        done
                        echo "]" >> "$output_file"
                        ;;
                    "!!map")
                        echo "  ${key} = {" >> "$output_file"
                        local nested_keys
                        nested_keys=$(yq eval "${key_path} | keys | .[]" "$input_file" 2>/dev/null || echo "")

                        while IFS= read -r nested_key; do
                            if [[ -n $nested_key ]]; then
                                local nested_path="${key_path}.${nested_key}"
                                local nested_type
                                nested_type=$(yq eval "${nested_path} | type" "$input_file")

                                case $nested_type in
                                    "!!seq")
                                        echo -n "    ${nested_key} = [" >> "$output_file"
                                        local nested_length
                                        nested_length=$(yq eval "${nested_path} | length" "$input_file")

                                        for ((j=0; j<nested_length; j++)); do
                                            if [[ $j -gt 0 ]]; then
                                                echo -n ", " >> "$output_file"
                                            fi

                                            local nested_item_value
                                            local nested_item_type
                                            nested_item_value=$(yq eval "${nested_path}[$j]" "$input_file")
                                            nested_item_type=$(yq eval "${nested_path}[$j] | type" "$input_file")

                                            echo -n "$(convert_value "$nested_item_value" "$nested_item_type")" >> "$output_file"
                                        done
                                        echo "]" >> "$output_file"
                                        ;;
                                    *)
                                        local nested_value
                                        nested_value=$(yq eval "$nested_path" "$input_file")
                                        echo "    ${nested_key} = $(convert_value "$nested_value" "$nested_type")" >> "$output_file"
                                        ;;
                                esac
                            fi
                        done <<< "$nested_keys"
                        echo "  }" >> "$output_file"
                        ;;
                    *)
                        local value
                        value=$(yq eval "$key_path" "$input_file")
                        echo "  ${key} = $(convert_value "$value" "$key_type")" >> "$output_file"
                        ;;
                esac
            fi
        done <<< "$keys"

        echo "}" >> "$output_file"
    fi
}

flatten_object() {
    local path="$1"
    local prefix="$2"
    local output_file="$3"

    local keys
    keys=$(yq eval "${path} | keys | .[]" "$input_file" 2>/dev/null || echo "")

    while IFS= read -r key; do
        if [[ -n $key ]]; then
            local key_path="${path}.${key}"
            local key_type
            key_type=$(yq eval "${key_path} | type" "$input_file")

            case $key_type in
                "!!seq")
                    echo -n "${prefix}${key} = [" >> "$output_file"
                    local length
                    length=$(yq eval "${key_path} | length" "$input_file")

                    for ((i=0; i<length; i++)); do
                        if [[ $i -gt 0 ]]; then
                            echo -n ", " >> "$output_file"
                        fi

                        local item_value
                        local item_type
                        item_value=$(yq eval "${key_path}[$i]" "$input_file")
                        item_type=$(yq eval "${key_path}[$i] | type" "$input_file")

                        echo -n "$(convert_value "$item_value" "$item_type")" >> "$output_file"
                    done
                    echo "]" >> "$output_file"
                    ;;
                "!!map")
                    flatten_object "$key_path" "${prefix}${key}." "$output_file"
                    ;;
                *)
                    local value
                    value=$(yq eval "$key_path" "$input_file")
                    echo "${prefix}${key} = $(convert_value "$value" "$key_type")" >> "$output_file"
                    ;;
            esac
        fi
    done <<< "$keys"
}

convert_yaml_to_tfvars() {
    local input_file="$1"
    local output_file="$2"
    local flatten="$3"
    local prefix="$4"

    # Create header
    {
        echo "# Generated from $(basename "$input_file")"
        echo "# Date: $(date)"
        echo ""
    } > "$output_file"

    # Get all top-level keys from YAML
    local keys
    keys=$(yq eval 'keys | .[]' "$input_file" 2>/dev/null || echo "")

    while IFS= read -r key; do
        if [[ -n $key ]]; then
            local key_type
            key_type=$(yq eval ".${key} | type" "$input_file")

            case $key_type in
                "!!seq")
                    process_array ".${key}" "$prefix" "$output_file"
                    ;;
                "!!map")
                    if [[ $flatten == true ]]; then
                        flatten_object ".${key}" "${prefix}${key}." "$output_file"
                    else
                        process_object ".${key}" "$prefix" "$output_file" "$flatten" 0
                    fi
                    ;;
                *)
                    local value
                    value=$(yq eval ".${key}" "$input_file")
                    echo "${prefix}${key} = $(convert_value "$value" "$key_type")" >> "$output_file"
                    ;;
            esac
            echo "" >> "$output_file"
        fi
    done <<< "$keys"
}

main() {
    local input_file=""
    local output_file="/dev/stdout"
    local flatten=false
    local prefix=""

    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                usage
                exit 0
                ;;
            -v|--version)
                version
                exit 0
                ;;
            -f|--flatten)
                flatten=true
                shift
                ;;
            -p|--prefix)
                if [[ -n ${2:-} ]]; then
                    prefix="$2"
                    shift 2
                else
                    error "Option --prefix requires an argument"
                fi
                ;;
            -*)
                error "Unknown option: $1"
                ;;
            *)
                if [[ -z $input_file ]]; then
                    input_file="$1"
                elif [[ -z $output_file ]] || [[ $output_file == "/dev/stdout" ]]; then
                    output_file="$1"
                else
                    error "Too many arguments"
                fi
                shift
                ;;
        esac
    done

    if [[ -z $input_file ]]; then
        error "Input YAML file is required"
    fi

    if [[ ! -f $input_file ]]; then
        error "Input file '$input_file' does not exist"
    fi

    check_dependencies

    # Validate YAML syntax
    if ! yq eval '.' "$input_file" >/dev/null 2>&1; then
        error "Invalid YAML syntax in '$input_file'"
    fi

    convert_yaml_to_tfvars "$input_file" "$output_file" "$flatten" "$prefix"

    if [[ $output_file != "/dev/stdout" ]]; then
        echo "Successfully converted '$input_file' to '$output_file'" >&2
    fi
}

main "$@"