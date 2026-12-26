from concurrent.futures import ThreadPoolExecutor

import pytest

from dcc_mcp_godot.tasks import queue_path, transact


@pytest.fixture
def db(tmp_path):
    (tmp_path / "project.godot").touch()
    return queue_path(tmp_path)


def test_one_agent_per_resource(db):
    for name in ["GPU", "gpu", "docs"]:
        transact(db, "add", title="Test", resource=name)
    with ThreadPoolExecutor(4) as pool:
        rows = list(pool.map(lambda n: transact(db, "claim", owner=str(n)), range(4)))
    assert sorted(row["resource"] for row in rows if row["claimed"]) == ["docs", "gpu"]
    assert all("lease" not in row for row in transact(db, "list")["tasks"])


def test_expiry_and_review(db):
    transact(db, "add", title="check")
    row = transact(db, "claim", owner="one", ttl=30, now=1)
    transact(db, "renew", task=1, token=row["lease"], note="at frame 12", ttl=30, now=20)
    assert not transact(db, "claim", owner="two", now=32)["claimed"]
    next_row = transact(db, "claim", owner="two", now=51)
    assert next_row["note"] == "at frame 12"
    with pytest.raises(ValueError):
        transact(db, "submit", task=1, token=row["lease"], note="late", now=52)
    with pytest.raises(ValueError):
        transact(db, "approve", task=1, now=52)
    submitted = transact(db, "submit", task=1, token=next_row["lease"], note="verified", now=52)
    assert submitted["status"] == "review"
    assert transact(db, "approve", task=1)["status"] == "done"


def test_repeated_expiry(db):
    transact(db, "add", title="stuck")
    for now in [0, 31, 62]:
        assert transact(db, "claim", owner="agent", ttl=30, now=now)["claimed"]
    assert not transact(db, "claim", owner="agent", now=94)["claimed"]
    assert transact(db, "list", now=95)["tasks"][0]["status"] == "blocked"
    assert transact(db, "requeue", task=1)["attempts"] == 0
