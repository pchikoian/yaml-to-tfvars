# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This repository contains a tool for converting YAML configuration files to Terraform variable files (.tfvars format). This is useful for managing infrastructure configurations where YAML provides better readability and structure, but Terraform requires .tfvars format for variable inputs.

## Development Setup

This is a new repository. Common development commands will be added here as the project structure is established.

## Architecture Notes

- The tool should handle YAML parsing and conversion to HCL (HashiCorp Configuration Language) .tfvars format
- Consider supporting nested YAML structures and proper type conversion (strings, numbers, booleans, lists, maps)
- Error handling for invalid YAML syntax and unsupported data types should be implemented
- The tool may support both CLI usage and programmatic API

## Common Patterns

When implementing this tool, consider:
- YAML file validation before conversion
- Preserving data types during conversion (strings should remain quoted, numbers unquoted, etc.)
- Handling special characters and escaping in string values
- Supporting both flat and nested variable structures
- Providing clear error messages for conversion failures