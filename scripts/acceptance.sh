#!/bin/bash
# Acceptance check for the corr-nonreserved patch.
#
# CHK1-CHK10: the ten SQL constructs that must work with an unquoted CORR.
# CHK11-CHK16: real ERP scenarios - index/view/trigger on a table named
#   CORR, a stored procedure that aggregates from CORR with
#   "into :r, :n", a subquery aliased CORR, a gbak round trip (backup,
#   gfix -replica none, restore) and the qualified corr.corr(1, 2) call,
#   which must keep failing (with -804 on the patched engine, -104 on a
#   vanilla one) and must never succeed silently.
#
# On a vanilla 5.0.4 engine everything referencing an unquoted CORR fails
# with -104 Token unknown, which is exactly the failure mode this script
# uses as a negative control in CI.
#
# Usage: scripts/acceptance.sh <docker-image>
#
# All statements run inside a container whose main process is the Firebird
# server, so the test databases in /tmp survive between statements.
set -u
IMG=${1:?usage: acceptance.sh <docker-image>}

C=corrfix-acc-$$
cleanup() { docker rm -f "$C" >/dev/null 2>&1; }
trap cleanup EXIT
fail() { echo "FAIL: $1"; echo "$out" | tail -40; exit 1; }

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
create database '/tmp/b.fdb' user 'SYSDBA' password 'masterkey' page_size 8192;
create table CORR (ID integer, A integer, B integer);
insert into CORR values (1, 1, 2);
insert into CORR values (2, 2, 4);
insert into CORR values (3, 3, 1);
commit;
create index IX_CORR on CORR (ID);
create or alter view V_CORR as select id, a, b from CORR;
select 'CHK11 ' || count(*) from V_CORR;
-- isql consumes every ';' as a statement terminator (the rest of the line
-- becomes the next statement), so a multi-line DDL block has to be wrapped
-- in a custom terminator to reach the parser as one statement.
set term @@;
create or alter trigger TG_CORR for CORR active before insert position 0 as
begin
    if (new.ID is null) then new.ID = 1;
end
@@
set term ;@@
-- the @@-terminated DDL lands on the user transaction, not on the
-- per-statement autocommit one, so it must be committed explicitly
commit;
select 'CHK12 ' || count(*) from rdb$triggers where rdb$trigger_name = 'TG_CORR';
set term @@;
create or alter procedure P_CORR returns (R varchar(20), N integer) as
begin
    select cast(round(corr(A, B), 4) as varchar(20)), count(*) from CORR into :R, :N;
    suspend;
end
@@
set term ;@@
commit;
select 'CHK13 ' || R || ',' || N from P_CORR;
select 'CHK14 ' || corr from (select corr(A, B) as CORR from CORR) where CORR is not null;
create database '/tmp/c.fdb' user 'SYSDBA' password 'masterkey' page_size 8192;
SQL
)
echo "$out"

echo "gbak round trip: backup of b.fdb -> gfix -replica none on c.fdb -> restore"
# the engine ships the legacy "gbak" binary: backup and restore take the
# database and the backup file as positional arguments
docker exec "$C" /opt/firebird/bin/gbak -b /tmp/b.fdb /tmp/backup.fbk \
    -user SYSDBA -password masterkey 2>&1 || fail "gbak: backup -b of /tmp/b.fdb"
docker exec "$C" /opt/firebird/bin/gfix -replica none -user SYSDBA -password masterkey /tmp/c.fdb 2>&1 \
    || fail "gbak: gfix -replica none on /tmp/c.fdb"
docker exec "$C" /opt/firebird/bin/gbak -replace /tmp/backup.fbk /tmp/c.fdb \
    -user SYSDBA -password masterkey 2>&1 || fail "gbak: restore into /tmp/c.fdb"

out2=$(docker exec -i "$C" /opt/firebird/bin/isql -q -user SYSDBA -password masterkey -i /dev/stdin 2>&1 <<'SQL'
connect '/tmp/c.fdb' user 'SYSDBA' password 'masterkey';
select 'CHK15 ' || count(*) from CORR;
select corr.corr(1, 2) from rdb$database;
SQL
)
out="$out
$out2"
echo "---- second session (restored database) ----"
echo "$out" | tail -8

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
contains "CHK11 3"         || fail "11. index + view on table CORR"
contains "CHK12 1"         || fail "12. trigger for CORR visible in rdb\$triggers"
contains "CHK13 -0.3273,3" || fail "13. procedure with corr(...) into :r, :n"
contains "CHK14 -0.3273"   || fail "14. subquery aliased CORR with where corr is not null"
contains "CHK15 3"         || fail "15. gbak restore of a dump containing table CORR"
contains "Function unknown" || fail "16. qualified corr.corr(1, 2) must keep failing"
contains "-804"            || fail "16. qualified corr.corr(1, 2) must fail with -804, not succeed"

contains "Token unknown" && fail "the parser still reports -104 Token unknown for CORR"

echo "PASS: all CHK1-CHK16 passed"
