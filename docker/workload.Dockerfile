FROM python:3.12-alpine
WORKDIR /app
RUN apk add --no-cache gcc musl-dev libpq-dev
COPY workload/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt
COPY workload/main.py /app/main.py
EXPOSE 8080
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "2"]
