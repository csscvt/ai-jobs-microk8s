from app import app

def test_health():
    r = app.test_client().get("/health")
    assert r.status_code == 200
    assert r.get_json()["status"] == "ok"

def test_page_accueil():
    r = app.test_client().get("/")
    assert r.status_code == 200
    assert "AI Jobs" in r.get_data(as_text=True)

def test_health_ko(tmp_path, monkeypatch):
    import app as module
    f = tmp_path / "ko"
    f.write_text("x")
    monkeypatch.setattr(module, "FICHIER_KO", str(f))
    r = module.app.test_client().get("/health")
    assert r.status_code == 503
