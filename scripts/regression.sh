#!/bin/bash
# Regression for the corr-nonreserved patch.
# Usage: scripts/regression.sh <docker-image>
#
# The success signature is the type of the error, not the absence of one:
# CORR must be recognized as an identifier, i.e. the query against the
# (nonexistent) CORR table must fail with -204 "Table unknown", not
# -104 "Token unknown". At the same time the CORR() aggregate must keep
# working: on the test points (1,2),(2,4),(3,1) it returns -0.327327.

set -u
IMG=$1

run() { docker run --rm --entrypoint /opt/firebird/bin/isql "$IMG" -q -user SYSDBA -password masterkey /tmp/t.fdb -i /dev/stdin; }

run <<'SQL' > /dev/null 2>&1
create database '/tmp/t.fdb' user 'SYSDBA' password 'masterkey';
SQL

out=$(run <<'SQL' 2>&1
set heading off;
set count off;
create table KT (id integer, a double precision, b double precision);
commit;
insert into KT values (1, 1.0, 2.0);
insert into KT values (2, 2.0, 4.0);
insert into KT values (3, 3.0, 1.0);
commit;
select 'agg=' || coalesce(cast(round(corr(a, b), 6) as varchar(12)),'NULL') from KT;
select 'ident=' || count(*) from CORR;
SQL
)

echo "$out"
echo "$out" | grep -q 'agg=-0.327327'   || { echo "FAIL: the CORR() aggregate is broken"; exit 1; }
echo "$out" | grep -q 'Table unknown'     || { echo "FAIL: CORR is not accepted as an identifier"; exit 1; }
echo "$out" | grep -q 'Token unknown'     && { echo "FAIL: CORR is still a reserved word"; exit 1; }
echo "PASS: CORR() aggregate works and CORR is a plain identifier (-204, not -104)"
