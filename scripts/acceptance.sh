#!/bin/bash
# Acceptance check for the corr-nonreserved patch: the ten constructs that
# must work with an unquoted CORR. On a vanilla 5.0.4 engine all of them
# except the last one fail with -104 Token unknown; the last one
# (select corr(1, 2) from rdb$database) must return NULL.
# Usage: scripts/acceptance.sh <docker-image>
#
# All statements run in one isql session inside a container whose main
# process is the Firebird server, so the test database in /tmp survives
# between statements.
set -u
IMG=${1:?usage: acceptance.sh <docker-image>}

C=corrfix-acc-$$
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
create database '/tmp/a.fdb' user 'SYSDBA' password 'masterkey' page_size 8192;
create table CORR (CORR_ID integer);
insert into CORR values (1);
insert into CORR values (2);
commit;
select 'CHK1 ' || count(*) from corr;
select first 1 'CHK2 42' from corr;
select 'CHK3 ' || corr_id from corr order by corr_id;
select 'CHK4 ' || count(*) from corr c;
select 'CHK5 ' || count(*) from corr c1 join corr c2 on c2.corr_id = c1.corr_id;
select 'CHK6 ' || corr.corr_id from corr;
select 'CHK7 ' || 1 as corr from rdb$database;
select 'CHK8 ' || count(*) from (select corr_id from corr) corr;
create table KT (corr integer);
select 'CHK9 KT' || count(*) from KT;
select 'CHK10 ' || coalesce(corr(1, 2), 'NULL-is-expected') from rdb$database;
SQL
)
echo "$out"

fail() { echo "FAIL: $1"; exit 1; }
contains() { case "$out" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

contains "CHK1 2"          || fail "1. select count(*) from corr"
contains "CHK2 42"         || fail "2. select first 1 1 from corr"
contains "CHK3 2"          || fail "3. select corr_id from corr order by corr_id"
contains "CHK4 2"          || fail "4. select count(*) from corr c"
contains "CHK5 2"          || fail "5. self join of corr on corr_id"
contains "CHK6 2"          || fail "6. select corr.corr_id from corr"
contains "CHK7 1"          || fail "7. select 1 as corr from rdb\$database"
contains "CHK8 2"          || fail "8. select count(*) from (select corr_id from corr) corr"
contains "CHK9 KT0"        || fail "9. create table KT (corr integer)"
contains "CHK10 NULL-is-expected" || fail "10. select corr(1, 2) from rdb\$database must return NULL"

contains "Token unknown" && fail "the parser still reports -104 Token unknown for CORR"

echo "PASS: all ten unquoted-CORR constructs work"
