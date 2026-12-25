FROM python:3.12-slim

WORKDIR /app
# ffmpeg: video thumbnails; poppler-utils: PDF thumbnails; 7zip: 7z/rar archives.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg poppler-utils \
    && (apt-get install -y --no-install-recommends 7zip || apt-get install -y --no-install-recommends p7zip-full) \
    && rm -rf /var/lib/apt/lists/*
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY *.py harrbor.png ./
COPY tests ./tests
ENV HARRBOR_DB_FILE=/data/harrbor.db
ENV HARRBOR_SETTINGS_FILE=/data/settings.json
VOLUME ["/data"]

EXPOSE 8080
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8080"]
