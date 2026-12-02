FROM golang:1.22-alpine AS builder
WORKDIR /src
COPY go.mod main.go transcoder.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /video-transcoder .

FROM alpine:3.20
RUN apk add --no-cache ffmpeg ca-certificates \
  && adduser -D -u 10001 transcoder
USER transcoder
WORKDIR /tmp
COPY --from=builder /video-transcoder /usr/local/bin/video-transcoder
EXPOSE 8090
ENTRYPOINT ["/usr/local/bin/video-transcoder"]
