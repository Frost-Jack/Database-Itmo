FROM postgres:16-alpine
USER root
RUN apk add --no-cache python3 py3-pip py3-virtualenv curl gettext bash
RUN python3 -m venv /opt/patroni-venv && \
    /opt/patroni-venv/bin/pip install --no-cache-dir "patroni[etcd3]" psycopg2-binary
ENV PATH="/opt/patroni-venv/bin:$PATH"
COPY patroni/entrypoint.sh /usr/local/bin/patroni-entrypoint.sh
COPY patroni/patroni.yml.template /etc/patroni/patroni.yml.template
COPY patroni/post_bootstrap.sh /etc/patroni/post_bootstrap.sh
RUN chmod +x /usr/local/bin/patroni-entrypoint.sh /etc/patroni/post_bootstrap.sh && \
    mkdir -p /var/lib/postgresql/data /var/run/postgresql && \
    chown -R postgres:postgres /var/lib/postgresql /var/run/postgresql /etc/patroni
USER postgres
ENTRYPOINT ["/usr/local/bin/patroni-entrypoint.sh"]
