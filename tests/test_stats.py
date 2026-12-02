from app import app

def test_stats_global():
    d = app.test_client().get("/api/stats").get_json()
    assert d["jobs"] == 1500
    assert d["avg_salary"] > 0

def test_stats_filtre():
    d = app.test_client().get("/api/stats?country=France&category=AI Engineering").get_json()
    assert 0 < d["jobs"] < 1500

def test_stats_vide():
    d = app.test_client().get("/api/stats?country=Mars").get_json()
    assert d["jobs"] == 0
