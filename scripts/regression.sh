#!/bin/bash
# Regression for the corr-nonreserved patch.
# Usage: scripts/regression.sh <docker-image>
#
# The image entrypoint starts the Firebird server only when the container
# runs its default command, so the test uses a named container whose main
# process is the server itself; every isql call runs inside that container,
# which is also what keeps the test database in /tmp alive between calls.
set -u
IMG=${1:?usage: regression.sh <docker-image>}

C=corrfix-reg-$$
cleanup() { docker rm -f "$C" >/dev/null 2>&1; }
trap cleanup EXIT

echo "Starting server container from $IMG"
docker run -d --name "$C" "$IMG" >/dev/null || { echo "FAIL: docker run failed"; exit 1; }

echo "Waiting for the server to accept connections"
ready=0
for i in $(seq 1 90); do
    docker exec "$C" rm -f /tmp/ready.fdb >/dev/null 2>&1
    # A fresh create-database statement doubles as the readiness probe:
    # it only succeeds once the server is up, and it does not touch
    # security5.fdb, whose header in the base image still names the
    # engine instance that baked it.
    if docker exec -i "$C" /opt/firebird/bin/isql -q -user SYSDBA -password masterkey -i /dev/stdin >/dev/null 2>&1 <<'PROBE'
create database '/tmp/ready.fdb' user 'SYSDBA' password 'masterkey' page_size 8192;
PROBE
    then
        ready=1
        break
    fi
    sleep 1
done
if [ "$ready" -ne 1 ]; then
    echo "FAIL: the server did not become ready in 90 s"
    exit 1
fi

out=$(docker exec -i "$C" /opt/firebird/bin/isql -q -user SYSDBA -password masterkey -i /dev/stdin 2>&1 <<'SQL'
create database '/tmp/t.fdb' user 'SYSDBA' password 'masterkey' page_size 8192;
create table KT (ID integer, A integer, B integer);
insert into KT values (1, 1, 2);
insert into KT values (2, 2, 4);
insert into KT values (3, 3, 1);
commit;
select 'agg=' || cast(corr(A, B) as numeric(18,6)) from KT;
select 'ident=' || count(*) from CORR;
SQL
)
echo "$out"

status=0
case "$out" in
    *agg=-0.327327*) : ;;
    *) echo "FAIL: the CORR() aggregate is broken"; status=1 ;;
esac
case "$out" in
    *"Table unknown"*) : ;;
    *) echo "FAIL: the unquoted table name CORR is not accepted"; status=1 ;;
esac
case "$out" in
    *"Token unknown"*) echo "FAIL: the parser does not recognize the CORR keyword (it is still reserved)"; status=1 ;;
esac
if [ "$status" -eq 0 ]; then
    echo "PASS: CORR works as an unquoted identifier and the CORR() aggregate is intact"
fi
exit "$status"
