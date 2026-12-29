"""Tabular files, queried in place with DuckDB: a schema, a page of rows, a profile.

The client never sends query text: it sends a sort and filters, checked against the file's own
columns, and every value is a bound parameter. DuckDB is also told it may read this one file and
nothing else, so even a mistake here could not reach other files or the network.
"""

import json
import math
import os
import re
from datetime import date, datetime, time, timedelta
from decimal import Decimal
from pathlib import Path

from adapters.base.errors import AdapterError

MAX_PAGE = 1000
MAX_FILTERS = 20
MAX_PROFILE_COLUMNS = 200
MAX_TEXT = 2000
HISTOGRAM_BINS = 20
OPERATORS = {"eq", "ne", "lt", "le", "gt", "ge", "contains", "startswith", "isnull", "notnull"}
NUMERIC = (
    "TINYINT",
    "SMALLINT",
    "INTEGER",
    "BIGINT",
    "HUGEINT",
    "UTINYINT",
    "USMALLINT",
    "UINTEGER",
    "UBIGINT",
    "UHUGEINT",
    "FLOAT",
    "DOUBLE",
    "DECIMAL",
)
TEMPORAL = (
    "DATE",
    "TIMESTAMP",
    "TIME",
    "TIMESTAMP WITH TIME ZONE",
    "TIMESTAMP_S",
    "TIMESTAMP_MS",
    "TIMESTAMP_NS",
)
FORMATS = {
    ".csv": "csv",
    ".tsv": "tsv",
    ".parquet": "parquet",
    ".pq": "parquet",
    ".json": "json",
    ".jsonl": "jsonl",
    ".ndjson": "jsonl",
    ".arrow": "arrow",
    ".feather": "arrow",
    ".ipc": "arrow",
}


def _problem(code: str, message: str) -> AdapterError:
    return AdapterError(code, message)


def format_of(path: str) -> str:
    suffix = Path(path).suffix.lower()
    if suffix in (".xlsx", ".xls"):
        raise _problem(
            "UNSUPPORTED_FORMAT", "Excel files are not supported yet: save the sheet as CSV."
        )
    if suffix not in FORMATS:
        raise _problem(
            "UNSUPPORTED_FORMAT",
            f"Files like {suffix or 'this'} cannot be shown as a table. "
            "Supported: CSV, TSV, Parquet, JSON, JSON Lines, Arrow.",
        )
    return FORMATS[suffix]


def _literal(text: str) -> str:
    return "'" + text.replace("'", "''") + "'"


def quote(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def _source_sql(kind: str, path: str) -> str:
    p = _literal(path)
    if kind == "csv":
        return f"read_csv({p}, auto_detect=true, sample_size=20480, ignore_errors=false)"
    if kind == "tsv":
        return f"read_csv({p}, auto_detect=true, delim='\\t', sample_size=20480)"
    if kind == "parquet":
        return f"read_parquet({p})"
    if kind == "json":
        return f"read_json({p}, auto_detect=true, format='auto')"
    if kind == "jsonl":
        return f"read_json({p}, auto_detect=true, format='newline_delimited')"
    raise _problem("UNSUPPORTED_FORMAT", "That is not a table format.")


def _open(path: str):
    """A read-only in-memory DuckDB with the file as view `src`, allowed to read only that file."""
    import duckdb

    if not isinstance(path, str) or not os.path.isabs(path) or "\x00" in path:
        raise _problem("INVALID_REQUEST", "A table is given by its full path.")
    if not os.path.isfile(path):
        raise _problem("ARTIFACT_NOT_FOUND", "The file was not found.")
    kind = format_of(path)
    real = str(Path(path).resolve())
    con = duckdb.connect(":memory:")
    try:
        con.execute("SET threads=4")
        con.execute("SET memory_limit='2GB'")
        con.execute("SET autoinstall_known_extensions=false")
        con.execute("SET autoload_known_extensions=false")
        con.execute(f"SET allowed_paths=[{_literal(real)}]")
        if kind == "arrow":
            import pyarrow as pa
            import pyarrow.ipc as ipc

            try:
                source = pa.memory_map(real)
                try:
                    table = ipc.open_file(source).read_all()
                except pa.ArrowInvalid:
                    source = pa.memory_map(real)
                    table = ipc.open_stream(source).read_all()
            except (pa.ArrowInvalid, pa.ArrowIOError) as error:
                raise _problem("ARTIFACT_CORRUPT", "This is not a readable Arrow file.") from error
            con.register("arrow_table", table)
            con.execute("CREATE VIEW src AS SELECT * FROM arrow_table")
        else:
            try:
                con.execute(f"CREATE VIEW src AS SELECT * FROM {_source_sql(kind, real)}")
                # Parsing errors show up on the first read, not when the view is made.
                con.execute("SELECT * FROM src LIMIT 0").fetchall()
            except duckdb.Error as error:
                raise _problem(
                    "ARTIFACT_CORRUPT", f"This file could not be read as {kind}: {_short(error)}"
                ) from error
        con.execute("SET enable_external_access=false")
        con.execute("SET lock_configuration=true")
    except Exception:
        con.close()
        raise
    return con, kind


def _short(error: Exception) -> str:
    first = str(error).strip().splitlines()[0] if str(error).strip() else "unknown error"
    return first[:200].replace(os.sep, "/") if len(first) > 200 else first


def _jsonable(value):
    if value is None or isinstance(value, (bool, int)):
        return value
    if isinstance(value, float):
        return None if (math.isnan(value) or math.isinf(value)) else value
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, (datetime, date, time)):
        return value.isoformat()
    if isinstance(value, timedelta):
        return str(value)
    if isinstance(value, (bytes, bytearray, memoryview)):
        return f"<{len(value)} bytes>"
    if isinstance(value, str):
        return value if len(value) <= MAX_TEXT else value[:MAX_TEXT] + "…"
    if isinstance(value, (list, tuple)):
        return [_jsonable(v) for v in value[:100]]
    if isinstance(value, dict):
        return {str(k): _jsonable(v) for k, v in list(value.items())[:100]}
    return str(value)[:MAX_TEXT]


def _columns(con) -> list[dict]:
    return [{"name": row[0], "type": row[1]} for row in con.execute("DESCRIBE src").fetchall()]


def describe(path: str) -> dict:
    con, kind = _open(path)
    try:
        columns = _columns(con)
        rows = con.execute("SELECT count(*) FROM src").fetchone()[0]
        return {
            "format": kind,
            "sizeBytes": os.path.getsize(path),
            "rowCount": rows,
            "columns": columns,
        }
    finally:
        con.close()


def _where(columns: list[dict], query: dict) -> tuple[str, list]:
    names = {c["name"] for c in columns}
    types = {c["name"]: c["type"] for c in columns}
    clauses: list[str] = []
    params: list = []
    filters = query.get("filters", [])
    if not isinstance(filters, list) or len(filters) > MAX_FILTERS:
        raise _problem("INVALID_REQUEST", f"At most {MAX_FILTERS} filters can be used.")
    for f in filters:
        if not isinstance(f, dict) or f.get("column") not in names or f.get("op") not in OPERATORS:
            raise _problem(
                "INVALID_REQUEST", "A filter names a column of this table and one of its operators."
            )
        col, op, value = quote(f["column"]), f["op"], f.get("value")
        if op == "isnull":
            clauses.append(f"{col} IS NULL")
        elif op == "notnull":
            clauses.append(f"{col} IS NOT NULL")
        elif op in ("contains", "startswith"):
            text = "" if value is None else str(value)
            escaped = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
            clauses.append(f"CAST({col} AS VARCHAR) ILIKE ? ESCAPE '\\'")
            params.append(f"%{escaped}%" if op == "contains" else f"{escaped}%")
        else:
            sign = {"eq": "=", "ne": "<>", "lt": "<", "le": "<=", "gt": ">", "ge": ">="}[op]
            if isinstance(value, (dict, list)):
                raise _problem("INVALID_REQUEST", "A filter value is a single number or text.")
            # Compared as the column's own type when the text converts to it (else the filter matches nothing);
            # a nested or odd type is compared as text. The type name comes from DuckDB's own description of the
            # file, and is checked to be a plain type name before it is used.
            kind = types[f["column"]]
            if value is None:
                clauses.append(
                    f"{col} IS NULL"
                    if op == "eq"
                    else f"{col} IS NOT NULL"
                    if op == "ne"
                    else "false"
                )
                continue
            if re.fullmatch(r"[A-Z_]+(\(\d+(, ?\d+)?\))?", kind) and not kind.startswith(
                ("STRUCT", "LIST", "MAP", "UNION", "ARRAY")
            ):
                clauses.append(f"{col} {sign} TRY_CAST(? AS {kind})")
            else:
                clauses.append(f"CAST({col} AS VARCHAR) {sign} ?")
            params.append(None if value is None else str(value))
    search = query.get("search")
    if search:
        if not isinstance(search, str) or len(search) > 200:
            raise _problem("INVALID_REQUEST", "Search text is at most 200 characters.")
        escaped = search.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        any_column = " OR ".join(
            f"CAST({quote(c['name'])} AS VARCHAR) ILIKE ? ESCAPE '\\'" for c in columns[:100]
        )
        if any_column:
            clauses.append(f"({any_column})")
            params.extend([f"%{escaped}%"] * len(columns[:100]))
    return (" WHERE " + " AND ".join(clauses)) if clauses else "", params


def read_page(path: str, query_json: str) -> dict:
    try:
        query = json.loads(query_json) if query_json else {}
    except ValueError as error:
        raise _problem("INVALID_REQUEST", "The page request is not valid JSON.") from error
    if not isinstance(query, dict):
        raise _problem("INVALID_REQUEST", "The page request must be an object.")
    offset, limit = query.get("offset", 0), query.get("limit", 100)
    if not (isinstance(offset, int) and offset >= 0) or not (
        isinstance(limit, int) and 1 <= limit <= MAX_PAGE
    ):
        raise _problem("INVALID_REQUEST", f"offset must be 0 or more and limit 1 to {MAX_PAGE}.")
    con, _kind = _open(path)
    try:
        columns = _columns(con)
        where, params = _where(columns, query)
        order = ""
        sort = query.get("sort")
        if sort:
            if not isinstance(sort, dict) or sort.get("column") not in {c["name"] for c in columns}:
                raise _problem("INVALID_REQUEST", "Sort by a column of this table.")
            order = f" ORDER BY {quote(sort['column'])} {'DESC' if sort.get('descending') else 'ASC'} NULLS LAST"
        import duckdb

        try:
            total = con.execute(f"SELECT count(*) FROM src{where}", params).fetchone()[0]
            rows = con.execute(
                f"SELECT * FROM src{where}{order} LIMIT ? OFFSET ?", [*params, limit, offset]
            ).fetchall()
        except duckdb.Error as error:
            raise _problem(
                "INVALID_REQUEST", f"That filter does not apply to this table: {_short(error)}"
            ) from error
        return {
            "columns": columns,
            "rows": [[_jsonable(v) for v in row] for row in rows],
            "total": total,
            "offset": offset,
        }
    finally:
        con.close()


def profile(path: str, query_json: str) -> dict:
    try:
        query = json.loads(query_json) if query_json else {}
    except ValueError as error:
        raise _problem("INVALID_REQUEST", "The profile request is not valid JSON.") from error
    con, _kind = _open(path)
    try:
        columns = _columns(con)
        wanted = query.get("columns") if isinstance(query, dict) else None
        if wanted is not None:
            if not isinstance(wanted, list) or not all(isinstance(w, str) for w in wanted):
                raise _problem("INVALID_REQUEST", "columns must be a list of names.")
            unknown = [w for w in wanted if w not in {c["name"] for c in columns}]
            if unknown:
                raise _problem("INVALID_REQUEST", f"This table has no column {unknown[0]!r}.")
            columns = [c for c in columns if c["name"] in wanted]
        columns = columns[:MAX_PROFILE_COLUMNS]
        rows = con.execute("SELECT count(*) FROM src").fetchone()[0]
        duplicates = (
            rows - con.execute("SELECT count(*) FROM (SELECT DISTINCT * FROM src)").fetchone()[0]
            if rows
            else 0
        )
        return {
            "rowCount": rows,
            "duplicateRows": duplicates,
            "columns": [_profile_column(con, c, rows) for c in columns],
        }
    finally:
        con.close()


def _profile_column(con, column: dict, rows: int) -> dict:
    name, kind = column["name"], column["type"]
    q = quote(name)
    base_type = kind.split("(")[0]
    numeric = base_type in NUMERIC
    result = {"name": name, "type": kind}
    count, distinct = con.execute(
        f"SELECT count({q}), approx_count_distinct({q}) FROM src"
    ).fetchone()
    result.update({"count": count, "nulls": rows - count, "distinct": distinct})
    if numeric and count:
        lo, hi, mean, std, q1, q2, q3 = con.execute(
            f"SELECT min({q}), max({q}), avg({q}), stddev_pop({q}), "
            f"quantile_cont({q}, 0.25), quantile_cont({q}, 0.5), quantile_cont({q}, 0.75) FROM src"
        ).fetchone()
        result.update(
            {
                "min": _jsonable(lo),
                "max": _jsonable(hi),
                "mean": _jsonable(mean),
                "std": _jsonable(std),
                "q25": _jsonable(q1),
                "median": _jsonable(q2),
                "q75": _jsonable(q3),
            }
        )
        if hi is not None and lo is not None and float(hi) > float(lo):
            width = (float(hi) - float(lo)) / HISTOGRAM_BINS
            bins = [0] * HISTOGRAM_BINS
            for b, n in con.execute(
                f"SELECT b, count(*) FROM (SELECT least(CAST(floor((CAST({q} AS DOUBLE) - ?) / ?) AS INTEGER), {HISTOGRAM_BINS - 1}) AS b "
                f"FROM src WHERE {q} IS NOT NULL AND isfinite(CAST({q} AS DOUBLE))) GROUP BY b",
                [float(lo), width],
            ).fetchall():
                bins[max(0, int(b))] += n
            result["histogram"] = {"start": float(lo), "width": width, "counts": bins}
    elif base_type in TEMPORAL and count:
        lo, hi = con.execute(f"SELECT min({q}), max({q}) FROM src").fetchone()
        result.update({"min": _jsonable(lo), "max": _jsonable(hi)})
    elif count and base_type in ("VARCHAR", "BOOLEAN", "ENUM"):
        top = con.execute(
            f"SELECT {q}, count(*) AS n FROM src WHERE {q} IS NOT NULL GROUP BY {q} ORDER BY n DESC, {q} LIMIT 5"
        ).fetchall()
        result["top"] = [{"value": _jsonable(v), "count": n} for v, n in top]
        if base_type == "VARCHAR":
            lo, hi = con.execute(f"SELECT min(length({q})), max(length({q})) FROM src").fetchone()
            result.update({"minLength": lo, "maxLength": hi})
    return result
