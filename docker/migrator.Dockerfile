FROM golang:1.24-alpine AS builder
RUN apk add --no-cache git
ENV CGO_ENABLED=0
RUN go install -tags 'postgres' github.com/golang-migrate/migrate/v4/cmd/migrate@v4.17.1
RUN go install github.com/realkarych/seqwall@latest

FROM alpine:3.19
RUN apk add --no-cache bash postgresql-client
COPY --from=builder /go/bin/migrate /usr/local/bin/migrate
COPY --from=builder /go/bin/seqwall /usr/local/bin/seqwall
WORKDIR /app
COPY migrations /app/migrations
COPY scripts /app/scripts
RUN chmod +x /app/scripts/*.sh
ENTRYPOINT ["/app/scripts/entrypoint.sh"]
