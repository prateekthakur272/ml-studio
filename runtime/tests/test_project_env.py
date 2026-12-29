"""A project's own environment and packages, with a stand-in for uv."""

import json
import stat
import sys
import time
import urllib.error

import pytest

from services import conversion, tasks
from services import project_env as pe


@pytest.fixture
def fake_uv(tmp_path, monkeypatch):
    """Acts like the parts of uv that are used, and records what it was asked."""
    log_file = tmp_path / "uv.log"
    body = tmp_path / "uv_body.py"
    body.write_text(
        f"""import json, os, sys
args = sys.argv[1:]
seen = {{k: v for k, v in os.environ.items() if k.startswith("UV_")}}
open({str(log_file)!r}, "a").write(json.dumps([args, seen, os.getcwd()]) + "\\n")
if args[0] == "sync":
    folder = os.environ["UV_PROJECT_ENVIRONMENT"]  # as real uv does: the app names the environment
    os.makedirs(folder + "/bin", exist_ok=True)
    if not os.path.exists(folder + "/bin/python"):
        os.symlink({sys.executable!r}, folder + "/bin/python")
    open(folder + "/pyvenv.cfg", "w").write("version_info = 3.12.9\\n")
if args[:2] == ["pip", "list"]:
    print(json.dumps([{{"name": "numpy", "version": "2.0"}}, {{"name": "six", "version": "1.17"}},
                      {{"name": "Pillow", "version": "11"}}]))
"""
    )
    script = tmp_path / "uv"
    script.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{body}" "$@"\n')
    script.chmod(script.stat().st_mode | stat.S_IEXEC)
    monkeypatch.setattr(conversion, "find_uv", lambda: str(script))
    return log_file


def calls(log_file):
    return [json.loads(line) for line in log_file.read_text().splitlines()]


def wait(task):
    deadline = time.monotonic() + 30
    while task.status not in tasks.TERMINAL and time.monotonic() < deadline:
        time.sleep(0.05)
    return task


def do(kind, project, **fields):
    config = {"project": str(project), "python_dir": str(project.parent / "pythons"), **fields}
    task = tasks.TaskManager().start("t", kind, json.dumps(config).encode())
    return wait(task), json.loads(task.events[-1][2])


@pytest.fixture
def project(tmp_path):
    folder = tmp_path / "proj"
    folder.mkdir()
    return folder


@pytest.mark.parametrize(
    ("kind", "fields"),
    [
        (pe.ADD, {"requirements": ["pandas>=2"]}),
        (pe.ADD, {"requirements": ["numpy==1.26.*", "scikit-learn[extra]>=1.4,<2"]}),
        (pe.ADD, {"requirements": ["Pillow"]}),
        (pe.REMOVE, {"names": ["six", "my_package.x"]}),
        (pe.SYNC, {"packages": ["torch"]}),
        (pe.SEARCH, {"query": "resnet"}),
    ],
)
def test_good_requests_are_accepted(kind, fields):
    pe.request(kind, {"project": "/p", **fields})


@pytest.mark.parametrize(
    ("kind", "fields", "words"),
    [
        (pe.ADD, {"requirements": []}, "must list"),
        (pe.ADD, {"requirements": "pandas"}, "must list"),
        (pe.ADD, {"requirements": ["--index-url=http://evil"]}, "not a package name"),
        (pe.ADD, {"requirements": ["pkg @ https://evil/x.zip"]}, "not a package name"),
        (pe.ADD, {"requirements": ["git+https://github.com/x/y"]}, "not a package name"),
        (pe.ADD, {"requirements": ["../local"]}, "not a package name"),
        (pe.ADD, {"requirements": ["a b"]}, "not a package name"),
        (pe.ADD, {"requirements": ["x" * 300]}, "not a package name"),
        (pe.ADD, {"requirements": ["pkg; os_name=='nt'"]}, "not a package name"),
        (pe.ADD, {"requirements": ["numpy"] * 60}, "must list"),
        (pe.REMOVE, {"names": ["pandas>=2"]}, "not a package name"),
        (pe.REMOVE, {"names": ["ipykernel"]}, "stays"),
        (pe.REMOVE, {"names": ["IPyKernel"]}, "stays"),
        (pe.REMOVE, {"names": ["grpcio"]}, "ML Studio's own runtime"),
        (pe.SYNC, {"packages": ["requests"]}, "may only name"),
        (pe.SEARCH, {"query": "x"}, "2 to 100"),
        (pe.ADD, {"requirements": ["a"], "python_dir": "relative"}, "absolute"),
        (pe.ADD, {"requirements": ["a"], "project": "relative"}, "absolute"),
    ],
)
def test_bad_requests_are_refused(kind, fields, words):
    config = {"project": "/p", **fields}
    with pytest.raises(ValueError, match=words):
        pe.request(kind, config)
    with pytest.raises(tasks.TaskError):
        tasks.TaskManager().start("x", kind, json.dumps(config).encode())


def test_sync_makes_the_projects_own_files_and_environment(fake_uv, project):
    task, last = do(pe.SYNC, project, packages=["torch"])
    assert task.status == "completed", last
    folder = project / ".mlstudio" / "python"
    pyproject = (folder / "pyproject.toml").read_text()
    assert '"ipykernel"' in pyproject and '"torch"' in pyproject and "package = false" in pyproject
    assert (folder / "uv.toml").is_file()
    install, sync, listing = calls(fake_uv)
    assert listing[0][:2] == ["pip", "list"]
    assert install[0] == ["python", "install", "3.12", "--no-bin"]
    assert sync[0][:4] == ["sync", "--python", "3.12", "--project"]
    # uv is told to use this project's settings and environment, and no other's.
    seen = sync[1]
    assert seen["UV_CONFIG_FILE"] == str(folder / "uv.toml")
    assert seen["UV_PROJECT_ENVIRONMENT"] == str(project / ".venv")
    assert seen["UV_PYTHON_PREFERENCE"] == "only-managed"
    assert seen["UV_PYTHON_INSTALL_DIR"] == str(project.parent / "pythons")
    assert "UV_NO_CONFIG" not in seen
    assert last["ready"] is True and last["python"] == str(project / ".venv" / "bin" / "python")
    assert last["python_version"] == "3.12.9"
    assert {p["name"]: p["direct"] for p in last["packages"]} == {
        "numpy": True,
        "Pillow": False,  # ML Studio's own runtime needs it
        "six": False,
    }
    assert [p["name"] for p in last["packages"] if p["locked"]] == ["Pillow"]


def test_the_projects_own_files_are_never_overwritten(fake_uv, project):
    folder = project / ".mlstudio" / "python"
    folder.mkdir(parents=True)
    (folder / "pyproject.toml").write_text(
        '[project]\nname = "mine"\nversion = "1"\ndependencies = ["numpy", "six"]\n'
    )
    (folder / "uv.toml").write_text('index-url = "https://example.test/simple"\n')
    do(pe.SYNC, project)
    assert 'name = "mine"' in (folder / "pyproject.toml").read_text()
    assert "example.test" in (folder / "uv.toml").read_text()


def test_a_second_sync_does_not_fetch_python_again(fake_uv, project):
    do(pe.SYNC, project)
    do(pe.SYNC, project)
    assert [c[0][0] for c in calls(fake_uv)] == ["python", "sync", "pip", "sync", "pip"]


def test_add_and_remove_pass_only_what_was_asked(fake_uv, project):
    do(pe.SYNC, project)
    task, last = do(pe.ADD, project, requirements=["six>=1.16", " pandas "])
    assert task.status == "completed", last
    add = [c for c in calls(fake_uv) if c[0][0] == "add"][0]
    assert add[0] == [
        "add",
        "--project",
        str(project / ".mlstudio" / "python"),
        "six>=1.16",
        "pandas",
    ]
    task, last = do(pe.REMOVE, project, names=["six"])
    assert [c[0] for c in calls(fake_uv) if c[0][0] == "remove"][0][-1] == "six"
    assert "packages" in last


def test_changing_packages_needs_the_environment_first(fake_uv, project):
    task, last = do(pe.ADD, project, requirements=["six"])
    assert task.status == "failed"
    assert "Create it first" in last["error"]
    assert not fake_uv.exists()


def test_two_projects_do_not_share_anything(fake_uv, tmp_path):
    one, two = tmp_path / "one", tmp_path / "two"
    one.mkdir()
    two.mkdir()
    do(pe.SYNC, one)
    do(pe.SYNC, two)
    ones = {c[1]["UV_PROJECT_ENVIRONMENT"] for c in calls(fake_uv) if c[0][0] == "sync"}
    assert ones == {str(one / ".venv"), str(two / ".venv")}
    assert (one / ".mlstudio/python/pyproject.toml") != (two / ".mlstudio/python/pyproject.toml")
    do(pe.ADD, one, requirements=["six"])
    # Only the first project's file was handed to uv for the change.
    added = [c for c in calls(fake_uv) if c[0][0] == "add"]
    assert len(added) == 1 and str(one) in added[0][0][2]


def test_list_reports_without_changing_anything(fake_uv, project):
    task, last = do(pe.LIST, project)
    assert task.status == "completed" and last["ready"] is False and last["packages"] == []
    do(pe.SYNC, project)
    before = len(calls(fake_uv))
    task, last = do(pe.LIST, project)
    assert last["ready"] is True and "numpy" in last["direct"]
    assert [c[0][0] for c in calls(fake_uv)[before:]] == ["pip"]


def test_one_change_at_a_time_in_a_project(fake_uv, project):
    do(pe.SYNC, project)
    lock = pe._lock(str(project))
    lock.acquire()
    try:
        task, last = do(pe.ADD, project, requirements=["six"])
    finally:
        lock.release()
    assert task.status == "failed" and "still running" in last["error"]


def test_search_finds_the_exact_name_first_then_suggestions(monkeypatch):
    seen = []

    def lookup(name):
        seen.append(name)
        if name == "pillow":
            return {
                "name": "pillow",
                "version": "11.0",
                "summary": "Imaging",
                "requires_python": ">=3.9",
                "source": "pypi",
            }
        return None

    monkeypatch.setattr(pe, "_lookup", lookup)
    results, note = pe.search("Pillow")
    assert results[0]["name"] == "pillow" and results[0]["source"] == "pypi"
    assert note == ""
    # Suggestions mention the words, and are marked as such.
    results, _ = pe.search("onnx")
    assert {"onnx", "onnxruntime"} <= {r["name"] for r in results}
    assert all(r["source"] == "popular" for r in results)
    assert len(results) <= 12


def test_search_without_the_network_still_suggests(monkeypatch):
    def offline(name):
        raise urllib.error.URLError("no route to host")

    monkeypatch.setattr(pe, "_lookup", offline)
    results, note = pe.search("torch")
    assert "Could not reach PyPI" in note
    assert any(r["name"] == "torch" for r in results)


def test_search_says_when_nothing_is_found(monkeypatch):
    monkeypatch.setattr(pe, "_lookup", lambda name: None)
    results, note = pe.search("zzzz-nothing-like-it")
    assert results == [] and "exact name" in note


def test_search_task_returns_results(monkeypatch):
    monkeypatch.setattr(pe, "_lookup", lambda name: None)
    task = tasks.TaskManager().start("s", pe.SEARCH, json.dumps({"query": "pandas"}).encode())
    wait(task)
    last = json.loads(task.events[-1][2])
    assert last["status"] == "completed"
    assert any(r["name"] == "pandas" for r in last["results"])


def test_the_name_helpers_follow_pep_503():
    assert pe.normalise("Scikit_Learn") == "scikit-learn"
    assert pe.requirement_name("Foo.Bar[extra]>=1") == "foo-bar"
    assert pe.requirement_name("numpy") == "numpy"


def test_the_runtimes_libraries_sit_in_a_block_of_the_projects_dependencies(fake_uv, project):
    done, _ = do(pe.SYNC, project)
    assert done.status == "completed"
    text = (project / ".mlstudio" / "python" / "pyproject.toml").read_text()
    assert "# >>> ML Studio runtime" in text and '"grpcio"' in text
    assert "llama-cpp-python" not in text
    import tomllib

    found = tomllib.loads(text)["project"]["dependencies"]
    names = [d.split(">")[0].split("=")[0] for d in found]
    assert "grpcio" in names and "ipykernel" in names and "numpy" in names


def test_a_sync_rewrites_the_block_and_keeps_the_projects_own_lines(fake_uv, project):
    do(pe.SYNC, project)
    file = project / ".mlstudio" / "python" / "pyproject.toml"
    edited = file.read_text().replace('    "grpcio",\n', "")
    edited = edited.replace(
        "# <<< end of ML Studio runtime\n", '# <<< end of ML Studio runtime\n    "mine>=1",\n'
    )
    file.write_text(edited)
    do(pe.SYNC, project)
    after = file.read_text()
    assert '"grpcio"' in after and '"mine>=1"' in after
    assert after.count("# >>> ML Studio runtime") == 1


def test_a_project_from_before_gets_the_block(fake_uv, project):
    folder = project / ".mlstudio" / "python"
    folder.mkdir(parents=True)
    (folder / "pyproject.toml").write_text(
        '[project]\nname = "x"\nversion = "0"\nrequires-python = ">=3.12"\n'
        'dependencies = [\n    "pandas",\n]\n'
    )
    done, _ = do(pe.SYNC, project)
    assert done.status == "completed"
    text = (folder / "pyproject.toml").read_text()
    assert '"grpcio"' in text and '"pandas"' in text


def test_llama_cpp_python_is_added_with_the_index_of_its_built_wheels(fake_uv, project):
    do(pe.SYNC, project)
    done, _ = do(pe.ADD, project, requirements=["llama-cpp-python"])
    assert done.status == "completed"
    added = [c for c in calls(fake_uv) if c[0][0] == "add"][0][0]
    assert "--index" in added
    assert added[added.index("--index") + 1].startswith(
        "https://abetlen.github.io/llama-cpp-python/"
    )
