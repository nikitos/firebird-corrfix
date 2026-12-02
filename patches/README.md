# Patches carried by this branch

This branch (and the Docker image built from it) carries two one-line
changes on top of the `v5.0.4` tag. The files below are the canonical
form of each change; the repository tree itself already contains them,
which is what the image build (COPY . /src) compiles.

* [01-corr-nonreserved.patch](01-corr-nonreserved.patch) - the grammar
  change: CORR is no longer a reserved word.
* [02-corrfix-version-marker.patch](02-corrfix-version-marker.patch) -
  the -corrfix marker in the version string, so an engine built from this
  tree is distinguishable from a vanilla 5.0.4.

Both apply cleanly to the `v5.0.4` tag of
[FirebirdSQL/firebird](https://github.com/FirebirdSQL/firebird):

    git checkout v5.0.4
    git apply 01-corr-nonreserved.patch 02-corrfix-version-marker.patch

## Patch 01 - corr-nonreserved

### What

A one-line grammar change in `src/dsql/parse.y`: the SQL:2003 reserved
word `CORR` is added to the `non_reserved_word` rule - the list of
"previously reserved words that may be used as identifiers".

After the patch `CORR` can be used as an unquoted identifier (table name,
column name, alias, subquery name):

```sql
SELECT COUNT(*) FROM CORR;
CREATE TABLE CORR (CORR_ID INTEGER);
SELECT 1 AS CORR FROM RDB$DATABASE;
```

### Why

Upstream Firebird 4 and 5 keep `CORR` reserved for the SQL:2003 aggregate
`CORR(X, Y)`, so a table named `CORR` must be quoted (`FROM "CORR"`).
Databases that contain an object named `CORR` created before the word
became reserved are easy to break: every unquoted reference to it fails
with `-104 Token unknown`.

With this patch such references work unquoted, as they do on engines
where the word is not reserved.

### Compatibility

* Exactly one word changes its status: `CORR` is no longer reserved.
  All other reserved words of the grammar remain reserved.
* The `CORR(X, Y)` aggregate keeps working unchanged, including in
  statements where `CORR` is also used as an identifier:

```sql
SELECT CORR(A, B) FROM T;            -- the aggregate
SELECT * FROM CORR C;                 -- a table named CORR
SELECT CORR(A, B) FROM CORR;         -- both at once
```

* One deliberate behavior difference: the qualified call
  `corr.corr(1, 2)` - previously a parser error (`-104 Token unknown`
  at the dot) - is now parsed as a qualified function name and fails at
  runtime with `-804 Function unknown`. It is still an error either
  way; the patch never makes it succeed silently.

### Build check

After the patch is applied, the `btyacc` run that generates
`src/dsql/parse.c` must print:

```
btyacc: 70 shift/reduce conflicts, 27 reduce/reduce conflicts.
YYTABLESIZE: 155753
```

Any other numbers mean the patch was not applied as intended.

## Patch 02 - corrfix version marker

### What

A one-line change in `src/jrd/license.h`: the `FB_VERSION` macro - the
string the server puts in its startup banner and that every client tool
(`isql`, `gfix`, `gpre`, ...) reports with `-version` - gets
`-corrfix` appended after the build number.

### Why

Without the marker a patched engine is indistinguishable from a vanilla
one by version reporting: the server banner and the tool version lines
read `LI-V5.0.4.1812` either way, and `rdb$get_context`'s
`ENGINE_VERSION` reports only major.minor.rev (`5.0.4`) by upstream
design. With the marker the version string reads
`LI-V5.0.4.1812-corrfix`, so any logs, `-version` output or monitoring
system can tell which engine a deployment actually runs.

### Verification

```
$ docker run --rm --entrypoint /opt/firebird/bin/isql <image> -z
isql version LI-V5.0.4.1812-corrfix Firebird 5.0
```

and the server log:

```
Starting Firebird TCP/IP server version LI-V5.0.4.1812-corrfix Firebird 5.0
```

The definitive runtime test remains a database-level one:

```sql
select 1 from CORR;
-- -204 Table unknown   => engine carries patch 01
-- -104 Token unknown   => vanilla engine
```

### Compatibility

* Only the reported string changes; the numeric version components
  (`FILE_VER_NUMBER`, ODS level, wire protocol compatibility) are
  untouched, so client/instance compatibility rules are unaffected.
* `FIREBIRD_VERSION` in the Docker image stays the plain semver
  `5.0.4` for tools that parse it; the corrfix flavor is carried by the
  version string marker and by the `FB_PATCH` environment variable.
