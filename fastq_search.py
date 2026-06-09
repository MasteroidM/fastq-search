import argparse
import csv
import gzip
import json
import logging
import os
import sys
import io
from dataclasses import asdict, dataclass
from multiprocessing import Pool
from pathlib import Path 
from typing import Iterator

# Schema
@dataclass
class FastqRecord:
    """Represents one Fastq record"""
    header: str
    sequence: str
    sep: str
    quality: str

    def __post_init__(self) -> None:
        if not self.header.startswith("@"):
            raise ValueError(f"Header must start wtih '@': {self.header[:60]!r}")
        if not self.sep.startswith("+"):
            raise ValueError(f"Separator must start with '+': {self.sep[:60]!r}")
        
    def contains(self, search_seq: str) -> bool:
        """Returns True if sequence appears"""
        return search_seq in self.sequence

    def to_fastq(self) -> str:
        """Return the record in FASTQ four-line format."""
        return f"{self.header}\n{self.sequence}\n{self.sep}\n{self.quality}\n"
    
@dataclass
class FileResult:
    """Per-file processing results returned from each worker process"""
    filename: str
    output_filename: str
    total_reads: int
    matched_reads: int

@dataclass
class Stats:
    """Aggregated Stats across all files"""
    search_sequence: str
    total_reads: int
    matched_reads: int
    unmatched_reads: int
    match_percentage: float

    @classmethod
    def from_counts(cls, seq: str, total: int, matched: int) -> "Stats":
        return cls(
            search_sequence=seq,
            total_reads=total,
            matched_reads=matched,
            unmatched_reads=total - matched,
            match_percentage=round((matched / total) * 100, 4) if total else 0.0,
        )
    
    def to_json(self, path: Path) -> None:
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(asdict(self), fh, indent=2)
    
    def to_csv(self, path: Path) -> None:
        with open(path, "w", newline="", encoding="utf-8") as fh:
            writer = csv.writer(fh)
            writer.writerow(["Metric", "Value"])
            writer.writerows([
                ("Search_Sequence", self.search_sequence),
                ("Total_Reads", self.total_reads),
                ("Matched_Reads", self.matched_reads),
                ("Unmatched_Reads", self.unmatched_reads),
                ("Match_Percentage", self.match_percentage),
            ])

# Logging function
def setup_logging() -> logging.Logger:
    """Logs to stdout; the shell wrapper appends that stream to pipeline.log."""
    logger = logging.getLogger("fastq_search")
    logger.setLevel(logging.INFO)
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(
        logging.Formatter("%(asctime)s %(levelname)s %(message)s",
                          datefmt="%Y-%m-%d %H:%M:%S")
    )
    logger.addHandler(handler)
    return logger

# Stream records
def iter_records(fh: io.TextIOBase) -> Iterator[FastqRecord]:
    while header := fh.readline():
        seq  = fh.readline()
        plus = fh.readline()
        qual = fh.readline()

        if not qual:
            raise ValueError("Truncated file - line count not divisible by 4")

        yield FastqRecord(
            header=header.rstrip(),
            sequence=seq.rstrip(),
            sep=plus.rstrip(),
            quality=qual.rstrip(),
        )

# Easy validation - check if the file line count is divisible by 4
# Output naming
def matched_output_path(filepath: Path, output_dir: Path) -> Path:
    if filepath.name.endswith(".fastq.gz"):
        sample_name = filepath.name[:-len(".fastq.gz")]
    else:
        sample_name = filepath.stem
    return output_dir / f"matched_reads_{sample_name}.fastq.gz"

# Worker process
def process_file(args: tuple[str, str, str]) -> FileResult:
    filepath_str, search_seq, output_dir_str = args
    filepath = Path(filepath_str)
    output_path = matched_output_path(filepath, Path(output_dir_str))
    temp_output_path = output_path.with_name(f"{output_path.name}.tmp.{os.getpid()}")
    total = matched = 0

    try:
        with gzip.open(filepath, "rt", encoding="utf-8") as fh, gzip.open(temp_output_path, "wt", encoding="utf-8") as out:
            for record in iter_records(fh):
                total += 1
                if record.contains(search_seq):
                    matched += 1
                    out.write(record.to_fastq())
        os.replace(temp_output_path, output_path)
    except Exception:
        if temp_output_path.exists():
            temp_output_path.unlink()
        raise

    return FileResult(str(filepath), str(output_path), total, matched)

# Main function
def main() -> None:
    parser = argparse.ArgumentParser(description="FASTQ validation and sequence search")
    parser.add_argument("--input",   required=True, help=".fastq.gz file or directory of .fastq.gz files")
    parser.add_argument("--search", required=True, help="search / search sequence (e.g. ATCTAGTA)")
    parser.add_argument("--output",  required=True, help="Output directory for stats.json and report.csv")
    parser.add_argument(
        "--processes",
        "--threads",
        dest="processes",
        type=int,
        default=1,
        help="Parallel worker processes (default: 1)",
    )
    args = parser.parse_args()
 
    log = setup_logging()
    log.info("Search Started")

    # Resolve Input Files
    input_path = Path(args.input)
    files = [input_path] if input_path.is_file() else sorted(input_path.glob("*.fastq.gz"))
 
    if not files:
        log.error("No .fastq.gz files found at: %s", args.input)
        sys.exit(1)
 
    log.info("Found %d .fastq.gz file(s)", len(files))
 
    output_dir = Path(args.output)
    output_dir.mkdir(parents=True, exist_ok=True)

    # Validate + Process
    log.info("FASTQ Validation Started (%d worker process(es))", args.processes)
    work = [(str(f), args.search, str(output_dir)) for f in files]
 
    try:
        with Pool(processes=args.processes) as pool:
            results = pool.map(process_file, work)
    except Exception as exc:
        logging.exception("Search Failed: %s", exc)
        sys.exit(1)
 
    log.info("FASTQ Validation Successful")
    log.info("Sequence Search Started")

    # Aggregate and write outputs
    stats = Stats.from_counts(
        seq=args.search,
        total=sum(r.total_reads   for r in results),
        matched=sum(r.matched_reads for r in results),
    )
 
    log.info(
        "Sequence Search Complete - total: %d | matched: %d | unmatched: %d | %.4f%%",
        stats.total_reads, stats.matched_reads, stats.unmatched_reads, stats.match_percentage,
    )
 
    stats.to_json(output_dir / "stats.json")
    log.info("Statistics Generated -> %s", output_dir / "stats.json")
 
    stats.to_csv(output_dir / "report.csv")
    log.info("Report Generated -> %s", output_dir / "report.csv")

    for result in results:
        log.info(
            "Matching Reads Written -> %s (%d/%d reads from %s)",
            result.output_filename,
            result.matched_reads,
            result.total_reads,
            result.filename,
        )
 
    log.info("Search Finished Successfully")
 

# Entrypoint
if __name__ == "__main__":
    main()
