[![Build Status (GitHub)](https://github.com/FirebirdSQL/firebird/actions/workflows/main.yml/badge.svg?branch=master)](https://github.com/FirebirdSQL/firebird/actions/workflows/main.yml?query=branch%3Amaster)
[![Build Status (AppVeyor)](https://ci.appveyor.com/api/projects/status/github/FirebirdSQL/firebird?branch=master&svg=true)](https://ci.appveyor.com/project/FirebirdSQL/firebird)

# Firebird README

Firebird is a relational database offering many ANSI SQL standard features that runs on Linux, Windows, MacOS and a variety of Unix platforms. Firebird offers excellent concurrency, high performance, and powerful language support for stored procedures and triggers. It has been used in production systems, under a variety of names, since 1981.

The Firebird Project is a commercially independent project of C/C++ programmers, technical advisors and supporters developing and enhancing a multi-platform relational database management system based on the source code released by Inprise Corporation on 25 July 2000.

## corr-nonreserved patch (this branch)

This branch is based on the `v5.0.4` tag and carries two one-line changes:

1. `src/dsql/parse.y` - the reserved word `CORR` is added to the
   `non_reserved_word` list, so it can be used as an unquoted identifier
   (a table, column or alias named `CORR`). This is the only grammar
   change: only `CORR` changes its reserved status, every other reserved
   word stays reserved, and the `CORR(X, Y)` aggregate behaves exactly as
   before.
2. `src/jrd/license.h` - the `-corrfix` marker in the version string, so
   an engine built from this tree is distinguishable from a vanilla one
   (see "How to tell whether the engine is patched" below).

Rationale, the exact hunks and the parser invariants (`btyacc`:
70 shift/reduce and 27 reduce/reduce conflicts, `YYTABLESIZE: 155753` -
unchanged by the patch) are in [patches/](patches/README.md).

Version: `5.0.4-corrfix` (base: upstream Firebird 5.0.4).

### How to tell whether the engine is patched

From the database - the definitive test:

```sql
select 1 from CORR;
-- -204 Table unknown   => engine carries the corr-nonreserved patch
-- -104 Token unknown   => vanilla engine (CORR is still reserved)
```

From the version string - an engine built from this tree carries the
marker in every version report:

```
$ docker run --rm --entrypoint /opt/firebird/bin/isql <image> -z
isql version LI-V5.0.4.1812-corrfix Firebird 5.0
```

and the server log banner reads `Starting Firebird TCP/IP server
version LI-V5.0.4.1812-corrfix Firebird 5.0`. (`rdb$get_context`'s
`ENGINE_VERSION` reports only major.minor.rev - `5.0.4` - by upstream
design, so use the version string or the SQL check above.)

### Differences from the base image

The Docker image replaces only the engine inside the official
`firebirdsql/firebird:5` image:

* **version string** - `LI-V5.0.4.1812-corrfix` instead of
  `LI-V5.0.4.1812` (the marker above);
* **stripped binaries** - the engine binaries are stripped in the build
  stage, before the final copy into the runtime image; the debug
  sections are the main reason a from-scratch engine build would
  otherwise far exceed the base image size;
* **no user or ownership changes** - the image runs as root exactly like
  the base image (`Config.User` stays empty, `/opt/firebird` stays
  root-owned), so operators that manage PVC ownership for the vanilla
  image keep working unchanged;
* **clean /tmp/firebird** - the base image ships stale lock, monitor and
  snapshot files left over from its build-time initialization; in a fresh
  container from the base image the first connect to `security5.fdb`
  fails with `Database already opened with engine instance, incompatible
  with current`. This image drops that state, and CI asserts it stays
  gone.

Everything else - entrypoint, `firebird.conf`, `security5.fdb`,
distribution, libraries - is the base image as-is.

### Docker image

`docker/Dockerfile` builds the engine from the repository tree itself
(`COPY . /src` plus a `.dockerignore` that keeps the context to the build
inputs): the tree already carries both changes, so what the branch builds
is exactly what the image ships - there is no second source of truth.
The base image is pinned by digest
(`firebirdsql/firebird:5@sha256:24acfd...`); bumping the pin is a PR on its
own.

The build configures a single target (Release): the native configure
hardcodes a `Debug Release` pair, but the image needs only Release, so
autogen is run with `NOCONFIGURE` and `FB_TARGETS` is pinned before the
configure step.

The image carries OCI provenance labels
(`org.opencontainers.image.source`, `.revision`, `.created`,
`.base.name`, `.base.digest`, `.version`), filled in by CI from the
commit the build ran on and the pinned base digest.

### CI

The upstream `CI` workflow is disabled in this fork (renamed to
`main.yml.disabled`): it builds a multi-platform, multi-target matrix
that is not needed here. The active workflow,
`.github/workflows/build.yml`:

* **tag push** (`v*`) - builds the image, runs all checks, publishes to
  GHCR under the tag;
* **branch push / PR** - builds and runs all checks, does not publish
  (the tag is a plain sha), so iterating on a branch never creates
  throwaway tags in the registry;
* **manual dispatch** - same as a tag push, published under
  `manual-<sha>`.

In every run the workflow verifies that the build context actually carries
the changes (greps `parse.y` and `license.h`), the `btyacc` parser
invariants (70/27, `YYTABLESIZE: 155753`), that the image ships no stale
`/tmp/firebird` state, and that the engine reports the `-corrfix` version
marker; then it runs the regression and the acceptance suite against the
built image, and the same acceptance suite against the pinned vanilla base
image as a negative control, with a `diff` of the two outputs showing what
the patch changes.

### Verification

```
scripts/regression.sh <image>
scripts/acceptance.sh <image>
```

`regression.sh` checks the two success signatures of the patch:

* `CORR(A, B)` still computes the Pearson correlation coefficient - on the
  test points `(1,2)`, `(2,4)`, `(3,1)` it must return `-0.327327`;
* `CORR` is now a plain identifier - a query against a nonexistent
  `CORR` table must fail with `-204 Table unknown`, not
  `-104 Token unknown`.

`acceptance.sh` runs sixteen checks. CHK1-CHK10 are the ten SQL
constructs that must work without quotes: a table and a column named
`CORR`, aliases, a self-join, a subquery, a column named `corr`, an alias
`corr`, and the `CORR(1, 2)` aggregate call. CHK11-CHK16 cover real ERP
scenarios: an index, a view and a trigger on a table named `CORR`, a
stored procedure that aggregates from `CORR` with `into :r, :n`, a
subquery aliased `CORR`, a gbak round trip (backup, `gfix -replica none`,
restore) of a database containing table `CORR`, and the qualified
`corr.corr(1, 2)` call, which must keep failing (with `-804 Function
unknown` on the patched engine, `-104 Token unknown` on a vanilla one)
and must never succeed silently. On vanilla 5.0.4 everything referencing
an unquoted `CORR` fails with `-104 Token unknown`, which is exactly the
failure mode CI uses as the negative control.

## Basic information

* https://www.firebirdsql.org/
* https://www.firebirdsql.org/en/historical-reference/
* https://www.firebirdsql.org/en/features/

## Documentation

* https://www.firebirdsql.org/en/documentation/
* https://www.firebirdfaq.org/

## Licensing

The source code is released under variants of the Mozilla Public Licence 1.1 (MPL):

* https://www.firebirdsql.org/en/initial-developer-s-public-license-version-1-0/
* https://www.firebirdsql.org/en/interbase-public-license/

## Development

The source code can be found at:  
https://github.com/FirebirdSQL/firebird

Build instructions are here:
https://www.firebirdsql.org/en/building-the-code/

Bugs and feature requests should be submitted at:  
https://github.com/FirebirdSQL/firebird/issues

You may find more details at:  
https://www.firebirdsql.org/en/development/
