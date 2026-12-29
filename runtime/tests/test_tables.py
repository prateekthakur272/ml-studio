"""Tabular files, queried in place by DuckDB: real files, real queries."""

import json

import pytest

from adapters import tables
from adapters.base.errors import AdapterError


def csv(tmp_path, name="d.csv", text=None):
    path = tmp_path / name
    path.write_text(
        text
        if text is not None
        else "id,name,score,when\n1,ann,0.5,2024-01-01\n2,bob,1.5,2024-01-02\n3,cy,,2024-01-03\n4,ann,2.5,2024-01-04\n5,dee,3.5,\n"
    )
    return str(path)


def q(**query):
    return json.dumps(query)


def code_of(call, *args):
    with pytest.raises(AdapterError) as caught:
        call(*args)
    return caught.value.code


# -- describing -------------------------------------------------------------------------------


def test_a_csv_is_described_with_types_and_row_count(tmp_path):
    d = tables.describe(csv(tmp_path))
    assert d["format"] == "csv" and d["rowCount"] == 5 and d["sizeBytes"] > 0
    assert {c["name"]: c["type"] for c in d["columns"]} == {
        "id": "BIGINT",
        "name": "VARCHAR",
        "score": "DOUBLE",
        "when": "DATE",
    }


def test_parquet_json_jsonl_and_arrow_are_read_the_same_way(tmp_path):
    import duckdb
    import pyarrow as pa
    import pyarrow.ipc as ipc

    con = duckdb.connect()
    con.execute("CREATE TABLE t AS SELECT * FROM (VALUES (1,'a'),(2,'b'),(3,'c')) v(n, s)")
    p = tmp_path / "t.parquet"
    con.execute(f"COPY t TO '{p}' (FORMAT parquet)")
    (tmp_path / "t.json").write_text('[{"n":1,"s":"a"},{"n":2,"s":"b"},{"n":3,"s":"c"}]')
    (tmp_path / "t.jsonl").write_text('{"n":1,"s":"a"}\n{"n":2,"s":"b"}\n{"n":3,"s":"c"}\n')
    table = pa.table({"n": [1, 2, 3], "s": ["a", "b", "c"]})
    with (
        pa.OSFile(str(tmp_path / "t.arrow"), "wb") as sink,
        ipc.new_file(sink, table.schema) as writer,
    ):
        writer.write_table(table)
    with (
        pa.OSFile(str(tmp_path / "t_stream.ipc"), "wb") as sink,
        ipc.new_stream(sink, table.schema) as writer,
    ):
        writer.write_table(table)
    for name, kind in [
        ("t.parquet", "parquet"),
        ("t.json", "json"),
        ("t.jsonl", "jsonl"),
        ("t.arrow", "arrow"),
        ("t_stream.ipc", "arrow"),
    ]:
        d = tables.describe(str(tmp_path / name))
        assert (d["format"], d["rowCount"]) == (kind, 3), name
        assert [c["name"] for c in d["columns"]] == ["n", "s"], name


def test_a_tab_separated_file_is_split_on_tabs(tmp_path):
    d = tables.describe(csv(tmp_path, "d.tsv", "a\tb\n1\tx y\n2\tz\n"))
    assert [c["name"] for c in d["columns"]] == ["a", "b"] and d["rowCount"] == 2


def test_files_that_are_not_tables_are_refused_with_a_reason(tmp_path):
    assert code_of(tables.describe, str(tmp_path / "missing.csv")) == "ARTIFACT_NOT_FOUND"
    (tmp_path / "a.png").write_bytes(b"x")
    assert code_of(tables.describe, str(tmp_path / "a.png")) == "UNSUPPORTED_FORMAT"
    (tmp_path / "a.xlsx").write_bytes(b"x")
    with pytest.raises(AdapterError, match="Excel"):
        tables.describe(str(tmp_path / "a.xlsx"))
    assert code_of(tables.describe, "relative.csv") == "INVALID_REQUEST"
    (tmp_path / "bad.parquet").write_bytes(b"not parquet at all")
    assert code_of(tables.describe, str(tmp_path / "bad.parquet")) == "ARTIFACT_CORRUPT"
    (tmp_path / "bad.arrow").write_bytes(b"not arrow")
    assert code_of(tables.describe, str(tmp_path / "bad.arrow")) == "ARTIFACT_CORRUPT"
    (tmp_path / "bad.json").write_text("{not json")
    assert code_of(tables.describe, str(tmp_path / "bad.json")) == "ARTIFACT_CORRUPT"


# -- pages ----------------------------------------------------------------------------------------


def test_a_page_has_rows_and_the_total(tmp_path):
    page = tables.read_page(csv(tmp_path), q(offset=1, limit=2))
    assert page["total"] == 5 and page["offset"] == 1
    assert [r[1] for r in page["rows"]] == ["bob", "cy"]
    assert page["rows"][0][3] == "2024-01-02"
    assert page["rows"][1][2] is None  # a missing value stays missing


def test_paging_covers_every_row_once(tmp_path):
    path = csv(tmp_path, text="n\n" + "\n".join(str(i) for i in range(2500)) + "\n")
    seen = []
    for offset in range(0, 2500, 1000):
        seen += [r[0] for r in tables.read_page(path, q(offset=offset, limit=1000))["rows"]]
    assert seen == list(range(2500))


def test_sorting_puts_missing_values_last_either_way(tmp_path):
    asc = tables.read_page(csv(tmp_path), q(sort={"column": "score"}))["rows"]
    desc = tables.read_page(csv(tmp_path), q(sort={"column": "score", "descending": True}))["rows"]
    assert [r[2] for r in asc] == [0.5, 1.5, 2.5, 3.5, None]
    assert [r[2] for r in desc] == [3.5, 2.5, 1.5, 0.5, None]


def test_filters_narrow_the_rows_and_the_total(tmp_path):
    p = csv(tmp_path)
    page = tables.read_page(p, q(filters=[{"column": "name", "op": "eq", "value": "ann"}]))
    assert (page["total"], [r[0] for r in page["rows"]]) == (2, [1, 4])
    assert (
        tables.read_page(p, q(filters=[{"column": "score", "op": "gt", "value": 1}]))["total"] == 3
    )
    assert tables.read_page(p, q(filters=[{"column": "score", "op": "isnull"}]))["total"] == 1
    assert tables.read_page(p, q(filters=[{"column": "score", "op": "notnull"}]))["total"] == 4
    assert (
        tables.read_page(p, q(filters=[{"column": "name", "op": "contains", "value": "N"}]))[
            "total"
        ]
        == 2
    )  # ann, ann
    assert (
        tables.read_page(p, q(filters=[{"column": "name", "op": "startswith", "value": "d"}]))[
            "total"
        ]
        == 1
    )
    both = tables.read_page(
        p,
        q(
            filters=[
                {"column": "name", "op": "eq", "value": "ann"},
                {"column": "score", "op": "gt", "value": 1},
            ]
        ),
    )
    assert [r[0] for r in both["rows"]] == [4]


def test_search_looks_in_every_column_and_percent_signs_are_just_text(tmp_path):
    p = csv(tmp_path)
    assert tables.read_page(p, q(search="2024-01-03"))["total"] == 1
    assert tables.read_page(p, q(search="ANN"))["total"] == 2
    assert tables.read_page(p, q(search="%"))["total"] == 0
    assert tables.read_page(p, q(search="_"))["total"] == 0


def test_a_filter_value_that_does_not_fit_the_column_matches_nothing_instead_of_failing(tmp_path):
    page = tables.read_page(
        csv(tmp_path), q(filters=[{"column": "id", "op": "eq", "value": "not a number"}])
    )
    assert page["total"] == 0


def test_bad_requests_are_refused(tmp_path):
    p = csv(tmp_path)
    for bad in [
        q(limit=0),
        q(limit=1001),
        q(offset=-1),
        q(offset="x"),
        q(sort={"column": "nope"}),
        q(sort="id"),
        q(filters=[{"column": "nope", "op": "eq", "value": 1}]),
        q(filters=[{"column": "id", "op": "drop"}]),
        q(filters=[{"column": "id", "op": "eq", "value": {"a": 1}}]),
        q(filters=[{"column": "id", "op": "isnull"}] * 21),
        q(search="x" * 201),
        "[1,2]",
        "{not json",
    ]:
        assert code_of(tables.read_page, p, bad) == "INVALID_REQUEST", bad


def test_column_names_and_values_that_look_like_sql_are_only_data(tmp_path):
    p = csv(tmp_path, text='id,na"me,x\n1,"a\'; DROP TABLE src; --",2\n2,b,3\n')
    cols = [c["name"] for c in tables.describe(p)["columns"]]
    assert 'na"me' in cols
    page = tables.read_page(
        p,
        q(
            sort={"column": 'na"me'},
            filters=[{"column": 'na"me', "op": "contains", "value": "'; DROP"}],
        ),
    )
    assert page["total"] == 1 and page["rows"][0][1].startswith("a'")
    assert tables.describe(p)["rowCount"] == 2
    assert (
        code_of(tables.read_page, p, q(sort={"column": "id; DROP TABLE src"})) == "INVALID_REQUEST"
    )


def test_a_path_with_quotes_works_and_cannot_reach_other_files(tmp_path):
    secret = tmp_path / "secret.csv"
    secret.write_text("password\nhunter2\n")
    odd = tmp_path / "it's a file.csv"
    odd.write_text("a\n1\n")
    assert tables.describe(str(odd))["rowCount"] == 1
    # DuckDB is told it may read this one file only: reading another through its own functions fails.
    con, _ = tables._open(str(odd))
    try:
        import duckdb

        with pytest.raises(duckdb.Error):
            con.execute(f"SELECT * FROM read_csv('{secret}')").fetchall()
        with pytest.raises(duckdb.Error):
            con.execute("SET enable_external_access=true")
    finally:
        con.close()


def test_values_of_every_kind_become_json(tmp_path):
    import duckdb

    con = duckdb.connect()
    p = tmp_path / "kinds.parquet"
    con.execute(
        "COPY (SELECT 1::HUGEINT AS big, 1.25::DECIMAL(10,2) AS dec, TIMESTAMP '2024-05-06 07:08:09' AS ts, "
        "[1,2,3] AS lst, {'a': 1, 'b': 'x'} AS st, '\\xC3\\xA9'::BLOB AS blob, 'nan'::DOUBLE AS nan, 'inf'::DOUBLE AS inf, "
        f"repeat('x', 5000) AS long) TO '{p}' (FORMAT parquet)"
    )
    row = tables.read_page(str(p), q())["rows"][0]
    json.dumps(row)  # nothing here may break the JSON the service sends
    by = dict(zip([c["name"] for c in tables.describe(str(p))["columns"]], row, strict=True))
    assert by["big"] == 1 and by["dec"] == "1.25" and by["ts"] == "2024-05-06T07:08:09"
    assert by["lst"] == [1, 2, 3] and by["st"] == {"a": 1, "b": "x"}
    assert by["blob"].startswith("<") and by["nan"] is None and by["inf"] is None
    assert len(by["long"]) < 2100 and by["long"].endswith("…")


# -- profiles -----------------------------------------------------------------------------------------


def test_a_profile_has_counts_statistics_and_a_histogram(tmp_path):
    prof = tables.profile(csv(tmp_path), "")
    assert prof["rowCount"] == 5 and prof["duplicateRows"] == 0
    cols = {c["name"]: c for c in prof["columns"]}
    score = cols["score"]
    assert (score["count"], score["nulls"]) == (4, 1)
    assert (score["min"], score["max"], score["mean"], score["median"]) == (0.5, 3.5, 2.0, 2.0)
    assert sum(score["histogram"]["counts"]) == 4 and len(score["histogram"]["counts"]) == 20
    assert cols["name"]["top"][0] == {"value": "ann", "count": 2}
    assert (
        cols["name"]["distinct"] == 4
        and cols["name"]["minLength"] == 2
        and cols["name"]["maxLength"] == 3
    )
    assert (cols["when"]["min"], cols["when"]["max"], cols["when"]["nulls"]) == (
        "2024-01-01",
        "2024-01-04",
        1,
    )


def test_duplicate_rows_are_counted(tmp_path):
    prof = tables.profile(csv(tmp_path, text="a,b\n1,x\n1,x\n2,y\n1,x\n"), "")
    assert prof["duplicateRows"] == 2


def test_a_constant_column_has_no_histogram_and_an_empty_table_profiles(tmp_path):
    col = tables.profile(csv(tmp_path, text="a\n5\n5\n5\n"), "")["columns"][0]
    assert col["min"] == col["max"] == 5 and "histogram" not in col
    empty = tables.profile(csv(tmp_path, "e.csv", "a,b\n"), "")
    assert empty["rowCount"] == 0 and empty["duplicateRows"] == 0


def test_a_profile_can_be_limited_to_some_columns(tmp_path):
    p = csv(tmp_path)
    assert [c["name"] for c in tables.profile(p, q(columns=["score"]))["columns"]] == ["score"]
    assert code_of(tables.profile, p, q(columns=["nope"])) == "INVALID_REQUEST"
    assert code_of(tables.profile, p, q(columns="score")) == "INVALID_REQUEST"
