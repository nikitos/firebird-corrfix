# Patch 01 — corr-nonreserved

## What

A one-line grammar change in `src/dsql/parse.y`: the SQL:2003 reserved
word `CORR` is added to the `non_reserved_word` rule — the list of
"previously reserved words that may be used as identifiers".

After the patch `CORR` can be used as an unquoted identifier (table name,
column name, alias, subquery name):

```sql
SELECT COUNT(*) FROM CORR;
CREATE TABLE CORR (CORR_ID INTEGER);
SELECT 1 AS CORR FROM RDB$DATABASE;
```

## Why

Upstream Firebird 4 and 5 keep `CORR` reserved for the SQL:2003 aggregate
`CORR(X, Y)`, so a table named `CORR` must be quoted (`FROM "CORR"`).
Databases that contain an object named `CORR` created before the word
became reserved are easy to break: every unquoted reference to it fails
with `-104 Token unknown`.

With this patch such references work unquoted, as they do on engines
where the word is not reserved.

## Compatibility

- Exactly one word changes its status: `CORR` is no longer reserved.
  All other reserved words of the grammar remain reserved.
- The `CORR(X, Y)` aggregate keeps working unchanged, including in
  statements where `CORR` is also used as an identifier:

```sql
SELECT CORR(A, B) FROM T;            -- the aggregate
SELECT * FROM CORR C;                 -- a table named CORR
SELECT CORR(A, B) FROM CORR;         -- both at once
```

- The parser table is unchanged in size and conflict profile: `btyacc`
  reports the same 70 shift/reduce and 27 reduce/reduce conflicts as the
  unpatched source, and `YYTABLESIZE` remains 155753.

## How to apply

The patch applies cleanly to the `v5.0.4` tag of
[FirebirdSQL/firebird](https://github.com/FirebirdSQL/firebird):

```sh
git checkout v5.0.4
git apply 01-corr-nonreserved.patch
```

## Build check

After the patch is applied, the `btyacc` run that generates
`src/dsql/parse.c` must print:

```
btyacc: 70 shift/reduce conflicts, 27 reduce/reduce conflicts.
YYTABLESIZE: 155753
```

Any other numbers mean the patch was not applied as intended.
