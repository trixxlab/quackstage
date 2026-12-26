from collections import Counter

import pytest

from dcc_mcp_godot import regression


@pytest.mark.parametrize("workers", [1, 2])
def test_regression_repeats_boundary(workers):
    chain = list(range(65))
    result = regression.find_boundary(chain, lambda n: "pass" if n < 36 else "fail", workers)
    assert (result["last_good"], result["first_bad"]) == (35, 36)
    counts = Counter(n for n, _ in result["runs"])
    assert counts[35] == counts[36] == 2
    assert len(result["runs"]) < 12


@pytest.mark.parametrize(
    "answers,status",
    [
        (["pass", "pass"], "invalid_endpoints"),
        (["pass", "fail", "timeout"], "inconclusive"),
        (["pass", "fail", "pass", "pass", "pass"], "unstable"),
    ],
)
def test_regression_does_not_blame_inconclusive_results(answers, status):
    result = regression.find_boundary(["a", "b", "c"], lambda _: answers.pop(0), 1)
    assert result["status"] == status
    assert "first_bad" not in result


def test_history_preserves_checkout(tmp_path):
    def git(*args):
        return regression.git(tmp_path, *args)

    git("init", "-q")
    git("config", "user.name", "Test")
    git("config", "user.email", "test@example.invalid")
    git("config", "commit.gpgsign", "false")
    (tmp_path / "test").write_text("1")
    git("add", "test")
    git("commit", "-qm", "first")
    git("commit", "--allow-empty", "-qm", "second")
    (tmp_path / "test").write_text("dirty")
    assert regression.history(tmp_path, "HEAD~1", "HEAD") == [
        git("rev-parse", "HEAD~1"),
        git("rev-parse", "HEAD"),
    ]
    assert (tmp_path / "test").read_text() == "dirty"
    with pytest.raises(ValueError):
        regression.history(tmp_path, "HEAD", "HEAD~1")
