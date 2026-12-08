FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY relay.py .
ENV PORT=7860
EXPOSE 7860
CMD ["python", "relay.py"]
