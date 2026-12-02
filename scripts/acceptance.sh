#!/bin/bash
# Acceptance check for the corr-nonreserved patch: ten constructs that
# must work without quotes. On vanilla Firebird 5.0.4 every one of them,
# except the last, fails with -104 "Token unknown".
#
# Usage: scripts/acceptance.sh <docker-image>

set -u
IMG=$1
FAIL=0

run() { docker run --rm --entrypoint /opt/firebird/bin/isql "$IMG" -q -user SYSDBA -password masterkey /tmp/a.fdb -i /dev/stdin 2>&1; }

check() {
  local name=$1 expect=$2 sql=$3
  local out
  out=$(printf "%s
" "$sql" | run)
  if printf "%s" "$out" | grep -q "Token unknown"; then
    echo "FAIL [$name]: -104 Token unknown - CORR still reserved"
    printf "%s
" "$out" | sed "s/^/    /"
    FAIL=1
  elif [ -n "$expect" ] && ! printf "%s" "$out" | grep -q "$expect"; then
    echo "FAIL [$name]: expected "$expect" in the output"
    printf "%s
" "$out" | sed "s/^/    /"
    FAIL=1
  else
    echo "PASS [$name]"
  fi
}

run <<EOSQL >/dev/null 2>&1
create database '/tmp/a.fdb' user 'SYSDBA' password 'masterkey';
EOSQL

# the test table the constructs refer to
out0=$(run <<EOSQL 2>&1
create table CORR (CORR_ID integer);
commit;
insert into CORR (CORR_ID) values (1);
insert into CORR (CORR_ID) values (2);
commit;
EOSQL
)
if printf "%s" "$out0" | grep -q "Token unknown"; then
  echo "FAIL [setup: create table CORR (CORR_ID integer)]: -104 Token unknown"
  printf "%s
" "$out0" | sed "s/^/    /"
  echo "The rest of the constructs need this table; aborting."
  exit 1
fi

check "select count(*) from corr" "2" "select count(*) from corr;"
check "select first 1 42 from corr" "42" "select first 1 42 from corr;"
check "select corr_id from corr order by corr_id" "2" "select corr_id from corr order by corr_id;"
check "select count(*) from corr c" "2" "select count(*) from corr c;"
check "select count(*) from corr c1 join corr c2 on c2.corr_id = c1.corr_id" "4" "select count(*) from corr c1 join corr c2 on c2.corr_id = c1.corr_id;"
check "select corr.corr_id from corr" "2" "select corr.corr_id from corr;"
check 'select 1 as corr from rdb$database' "CORR" 'select 1 as corr from rdb$database;'
check "select count(*) from (select corr_id from corr) corr" "2" "select count(*) from (select corr_id from corr) corr;"
check "create table KT (corr integer)" "KT0" "create table KT (corr integer); commit; select 'KT' || count(*) from KT;"
check 'select corr(1, 2) from rdb$database' "NULL" 'select corr(1, 2) from rdb$database;'

if [ "$FAIL" = 0 ]; then
  echo "PASS: all ten constructs work without quotes"
else
  echo "FAIL: see above"
fi
exit $FAIL
