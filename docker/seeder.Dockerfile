FROM python:3.12-alpine
RUN apk add --no-cache bash
WORKDIR /app
COPY seeder/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt
COPY seeder /app/seeder
CMD ["python", "/app/seeder/seed.py"]
