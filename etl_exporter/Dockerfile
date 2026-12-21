# ETL exporter image. Base is free Python (PSF License).
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY etl_exporter.py .
EXPOSE 9200
# No credentials in the image. jobs.json is mounted at runtime.
CMD ["python", "etl_exporter.py", "--config", "/app/jobs.json"]
