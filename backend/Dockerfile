FROM golang:1.26

RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace/backend
COPY backend/go.mod ./
COPY backend ./

EXPOSE 8080
CMD ["go", "run", "./cmd/server"]
