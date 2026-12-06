FROM python:3.15-slim
# Take Debian security fixes that landed after the base image was published (the CI image scan fails on fixable HIGH/CRITICAL)
RUN apt-get update && apt-get upgrade -y --no-install-recommends && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
# Install the app's packages, then remove pip itself: the agent never needs it at runtime, and pip's own
# bundled libraries (for example msgpack) would otherwise show up in the image scan.
RUN pip install --no-cache-dir -r requirements.txt \
 && python -m pip uninstall -y pip \
 && rm -rf /usr/local/lib/python3*/ensurepip/_bundled
COPY main.py .
RUN useradd -u 10001 app && chown -R app /app
USER 10001
EXPOSE 8080
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080"]
