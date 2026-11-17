from app import app


def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health():
    response = client().get("/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


def test_create_incident_requires_title():
    response = client().post("/incidents", json={"severity": "P1"})
    assert response.status_code == 400


def test_create_incident_rejects_bad_severity():
    response = client().post("/incidents", json={"title": "x", "severity": "P9"})
    assert response.status_code == 400