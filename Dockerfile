FROM python:3.11-slim

WORKDIR /app

RUN useradd --create-home --shell /usr/sbin/nologin appuser

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY fastq_search.py run_pipeline.sh ./

RUN chmod +x /app/run_pipeline.sh \
    && chown -R appuser:appuser /app

USER appuser

ENTRYPOINT ["/app/run_pipeline.sh"]
CMD ["/input", "ATCTAGTA", "/output", "1"]
