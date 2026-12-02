[![Build Status (GitHub)](https://github.com/FirebirdSQL/firebird/actions/workflows/main.yml/badge.svg?branch=master)](https://github.com/FirebirdSQL/firebird/actions/workflows/main.yml?query=branch%3Amaster)
[![Build Status (AppVeyor)](https://ci.appveyor.com/api/projects/status/github/FirebirdSQL/firebird?branch=master&svg=true)](https://ci.appveyor.com/project/FirebirdSQL/firebird)

# Firebird README

Firebird is a relational database offering many ANSI SQL standard features that runs on Linux, Windows, MacOS and a variety of Unix platforms. Firebird offers excellent concurrency, high performance, and powerful language support for stored procedures and triggers. It has been used in production systems, under a variety of names, since 1981.

The Firebird Project is a commercially independent project of C/C++ programmers, technical advisors and supporters developing and enhancing a multi-platform relational database management system based on the source code released by Inprise Corporation on 25 July, 2000.

## corr-nonreserved patch (this branch)

This branch is based on the `v5.0.4` tag and carries a one-line patch in
`src/dsql/parse.y`: the reserved word `CORR` is added to the
`non_reserved_word` list, so it can be used as an unquoted identifier
(a table, column or alias named `CORR`). Compatibility in one line: only
`CORR` changes its reserved status - every other reserved word stays
reserved, and the `CORR(X, Y)` aggregate behaves exactly as before.
Rationale, the exact patch and the build check are in
[patches/](patches/README.md).

Version: `5.0.4-corrfix` (base: upstream Firebird 5.0.4).

### Docker image

`docker/Dockerfile` compiles the engine inside the official
`firebirdsql/firebird:5` image (Debian 13, ICU 76) and replaces only the
engine files under `/opt/firebird`, so the runtime image stays on the same
distribution and library versions as the official one.

```
docker build -f docker/Dockerfile -t firebird-corrfix .
```

The build configures a single target (Release): the native configure
hardcodes a `Debug Release` pair, but the image needs only Release, so
autogen is run with `NOCONFIGURE` and `FB_TARGETS` is pinned before the
configure step. The image also drops the stale `/tmp/firebird` runtime
state (lock, monitor and snapshot files) that the base image inherits from
its build-time initialization; without that, the first connect to
`security5.fdb` in a fresh container fails with `Database already opened
with engine instance, incompatible with current`.

In this fork the upstream `CI` workflow is disabled (renamed to
`main.yml.disabled`): it builds a multi-platform, multi-target matrix that
is not needed here. The only active workflow, `.github/workflows/build.yml`,
builds the image on tag push, verifies that the patch did not change the
parser (`btyacc`:
70 shift/reduce and 27 reduce/reduce conflicts, `YYTABLESIZE: 155753`),
runs the regression and the acceptance suite, and pushes the image to
GHCR.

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

`acceptance.sh` runs ten constructs that must work without quotes: a table
and a column named `CORR`, aliases, a self-join, a subquery, a column named
`corr`, an alias `corr`, and the `CORR(1, 2)` aggregate call. On vanilla
5.0.4 every construct except the aggregate call fails with `-104`.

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
