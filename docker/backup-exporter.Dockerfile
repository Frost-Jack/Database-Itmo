FROM python:3.12-alpine
WORKDIR /app
COPY backup_exporter/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt
COPY backup_exporter/exporter.py /app/exporter.py
EXPOSE 9188
CMD ["python", "-u", "/app/exporter.py"]
