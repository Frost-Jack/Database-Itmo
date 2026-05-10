FROM alpine:3.19
RUN apk add --no-cache \
    postgresql16-client \
    bash \
    curl \
    coreutils \
    ca-certificates
RUN curl -fsSL https://dl.min.io/client/mc/release/linux-amd64/mc -o /usr/local/bin/mc \
    && chmod +x /usr/local/bin/mc
# supercronic — контейнер-френдли cron: stdout-логи, корректные сигналы, без setpgid-проблем.
RUN curl -fsSL https://github.com/aptible/supercronic/releases/download/v0.2.31/supercronic-linux-amd64 \
        -o /usr/local/bin/supercronic \
    && chmod +x /usr/local/bin/supercronic
COPY backup/backup.sh /usr/local/bin/backup.sh
COPY backup/entrypoint.sh /entrypoint.sh
RUN chmod +x /usr/local/bin/backup.sh /entrypoint.sh
ENTRYPOINT ["/entrypoint.sh"]
