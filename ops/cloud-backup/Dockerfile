FROM postgres:17-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-psycopg openssl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /job
COPY test_postgres.py recover.py backup.py test_backup.py ./
USER postgres
ENTRYPOINT ["/usr/bin/python3", "-B"]
CMD ["backup.py"]
