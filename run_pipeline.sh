#!/usr/bin/env bash

set -euo pipefail

usage() {
    echo "Usage: $0 <input.fastq.gz|input_dir> <search_sequence> <output_dir> [threads]"
    echo "Example: $0 input/ ATCTAGTA output/ 4"
}

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
    usage
    exit 1
fi

INPUT_PATH="$1"
SEARCH_SEQ="$2"
OUTPUT_DIR="$3"
THREADS="${4:-1}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON_SCRIPT="${SCRIPT_DIR}/fastq_search.py"

mkdir -p "$OUTPUT_DIR" || {
    echo "ERROR: Could not create output directory: $OUTPUT_DIR"
    exit 1
}

LOG_FILE="${OUTPUT_DIR}/pipeline.log"
: > "$LOG_FILE"

log() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "${ts} ${level} ${msg}" | tee -a "$LOG_FILE"
}

check_gzip_file() {
    local file="$1"
    local magic
    magic="$(od -A n -N 2 -t x1 "$file" | tr -d ' \n')"
    if [ "${magic,,}" != "1f8b" ]; then
        log "ERROR" "File is not gzip compressed: $file"
        return 1
    fi
}

log "INFO" "Pipeline Started"
log "INFO" "Input: $INPUT_PATH"
log "INFO" "Search Sequence: $SEARCH_SEQ"
log "INFO" "Output Directory: $OUTPUT_DIR"
log "INFO" "Threads: $THREADS"

if [ ! -e "$INPUT_PATH" ]; then
    log "ERROR" "Input path not found: $INPUT_PATH"
    exit 1
fi

if [ ! -f "$PYTHON_SCRIPT" ]; then
    log "ERROR" "Python script not found: $PYTHON_SCRIPT"
    exit 1
fi

if [ -f "$INPUT_PATH" ]; then
    check_gzip_file "$INPUT_PATH" || exit 1
elif [ -d "$INPUT_PATH" ]; then
    shopt -s nullglob
    fastq_files=("$INPUT_PATH"/*.fastq.gz)
    shopt -u nullglob

    if [ "${#fastq_files[@]}" -eq 0 ]; then
        log "ERROR" "No .fastq.gz files found in directory: $INPUT_PATH"
        exit 1
    fi

    for file in "${fastq_files[@]}"; do
        check_gzip_file "$file" || exit 1
    done
else
    log "ERROR" "Input path is neither a file nor a directory: $INPUT_PATH"
    exit 1
fi

log "INFO" "GZIP compression verified"
log "INFO" "Launching fastq_search.py"

if python3 "$PYTHON_SCRIPT" \
    --input "$INPUT_PATH" \
    --search "$SEARCH_SEQ" \
    --output "$OUTPUT_DIR" \
    --threads "$THREADS" \
    >> "$LOG_FILE" 2>&1
then
    log "INFO" "Pipeline Finished Successfully"
else
    exit_code=$?
    log "ERROR" "Python execution failed with exit code $exit_code"
    exit "$exit_code"
fi
