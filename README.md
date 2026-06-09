This project searches gzip-compressed FASTQ files for a DNA sequence, writes matching reads to compressed FASTQ outputs, and generates summary statistics, a CSV report, and a pipeline log.

## Build Instructions

The pipeline uses Python 3.11 and only standard-library modules. No third-party packages are required.

To build the Docker image:

```bash
docker build -t fastq-search .
```

The Docker image uses `python:3.11-slim`, installs dependencies from `requirements.txt`, and runs the pipeline as a non-root user.

## Run Instructions

### Run with Docker

Default Docker run:

```bash
docker run \
  -v "$(pwd)/input:/input" \
  -v "$(pwd)/output:/output" \
  fastq-search
```

The default container command is equivalent to:

```bash
/app/run_pipeline.sh /input ATCTAGTA /output 1
```

To provide custom input, search sequence, output directory, and thread count:

```bash
docker run \
  -v "$(pwd)/input:/input" \
  -v "$(pwd)/output:/output" \
  fastq-search /input ATCTAGTA /output 4
```

To process a single FASTQ file instead of an input directory:

```bash
docker run \
  -v "$(pwd)/input:/input" \
  -v "$(pwd)/output:/output" \
  fastq-search /input/Sample1_R1_001.fastq.gz ATCTAGTA /output 1
```

### Run with Shell Script

Linux/macOS:

```bash
./run_pipeline.sh input/ ATCTAGTA output/ 4
```

Windows:

```bat
run_pipeline.bat input ATCTAGTA output 4
```

The runner accepts either a single `.fastq.gz` file or a directory containing `.fastq.gz` files.

### Run Python Directly

```bash
python fastq_search.py --input input --search ATCTAGTA --output output --threads 4
```

When Python is run directly, log messages are written to stdout. `pipeline.log` is created by `run_pipeline.sh`, `run_pipeline.bat`, or the Docker entrypoint, which all wrap the Python script and redirect its logs into the output directory.

## Output Files

For each input FASTQ file, the runner writes one matched-read FASTQ file named from the input file:

```text
output/
|-- matched_reads_<input_name>.fastq.gz
|-- stats.json
|-- report.csv
`-- pipeline.log
```

For example:

```text
input/Sample1_R1_001.fastq.gz -> output/matched_reads_Sample1_R1_001.fastq.gz
input/Sample1_R2_001.fastq.gz -> output/matched_reads_Sample1_R2_001.fastq.gz
input/Control.fastq.gz        -> output/matched_reads_Control.fastq.gz
```

Each matched-read FASTQ contains only records whose sequence line contains the search sequence. Read identifiers, DNA sequences, separator lines, quality scores, and the four-line FASTQ structure are preserved.

`stats.json` contains:

```json
{
  "search_sequence": "ATCTAGTA",
  "total_reads": 100000,
  "matched_reads": 2500,
  "unmatched_reads": 97500,
  "match_percentage": 2.5
}
```

`report.csv` contains the same metrics in CSV format.

## Design Assumptions

- Input files are gzip-compressed FASTQ files with the `.fastq.gz` extension.
- Each FASTQ record occupies exactly four lines.
- A valid FASTQ record starts with `@` on the header line and `+` on the separator line.
- A read is considered a match when the search sequence appears anywhere in the read sequence.
- When an input directory is provided, all `.fastq.gz` files in that directory are processed.
- Matched output files are named from the input FASTQ filename.
- Summary statistics are aggregated across all processed files.

## Parallel Processing Approach

The Python program uses `multiprocessing.Pool`. Each worker process receives one FASTQ file, streams records from that file, validates records, searches for matching reads, writes matched records to a compressed output FASTQ named after the input file, and returns per-file counts.

The `--threads` argument controls the maximum worker process count. When an input directory contains multiple FASTQ files, those files can be processed in parallel.

## Performance Considerations

- FASTQ records are processed with a streaming iterator.
- The implementation does not read entire FASTQ files into memory.
- FASTQ validation and sequence search happen in the same streaming pass, so each input file is not read twice.
- Matching records are written as they are found, so memory usage stays bounded by one FASTQ record per worker.
- Matched reads are first written to a temporary gzip file and then moved into place only after the input FASTQ validates successfully.
- Gzip input and output are streamed.

## Limitations

- Parallelism is file-level. If only one FASTQ file is provided, only one worker performs the search even if `--threads` is greater than 1.
- A single ordinary `.fastq.gz` file is not split across workers because gzip streams are not safely seekable by arbitrary byte offsets. Faster single-file processing would require a splittable compression format, an index, or a separate chunking strategy that preserves FASTQ record boundaries.
- Output filenames are based on input basenames. If two input files with the same basename are processed from different directories into the same output directory, the later output could overwrite the earlier one.
