#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
# No bind mounts, application environment, published ports or external DB.
migration=../../supabase/migrations/20261225130000_isolate_privileged_rpc.sql
rollback=../../supabase/rollback/20261225130000_isolate_privileged_rpc.sql
# Restore the pre-migration definitions, test the change and prove rollback/reapply.
cat baseline.sql rpc-fixtures.sql "$rollback" "$migration" scenarios.sql rpc-tests.sql \
  "$rollback" "$migration" | docker run --rm -i --network none \
  --user postgres --entrypoint bash postgres:17-bookworm -euc '
    initdb -D /tmp/pg --auth-local=trust --auth-host=reject >/dev/null
    pg_ctl -D /tmp/pg -o "-k /tmp -c listen_addresses=" -l /tmp/pg.log -w start
    psql -X -q -h /tmp -d postgres -v ON_ERROR_STOP=1 --single-transaction -f -
    pg_ctl -D /tmp/pg -m fast -w stop
  '
