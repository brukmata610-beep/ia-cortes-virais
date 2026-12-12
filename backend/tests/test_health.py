import httpx

SUPABASE_URL = "https://example.supabase.co"


def test_health_responde_ok(client):
    response = client.get("/health")

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["version"]


def test_ready_sem_configuracao_retorna_503(client, use_settings):
    use_settings()

    response = client.get("/health/ready")

    assert response.status_code == 503
    assert "SUPABASE_URL" in response.json()["error"]["message"]


def test_ready_ok_quando_supabase_responde(client, use_settings, mock_supabase):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")
    visto = {}

    def handler(request: httpx.Request) -> httpx.Response:
        visto["url"] = str(request.url)
        visto["apikey"] = request.headers.get("apikey")
        return httpx.Response(200, json={"name": "GoTrue"})

    mock_supabase(handler)

    response = client.get("/health/ready")

    assert response.status_code == 200
    assert response.json() == {"status": "ready", "supabase": "ok"}
    assert visto["url"] == f"{SUPABASE_URL}/auth/v1/health"
    assert visto["apikey"] == "anon"


def test_ready_retorna_503_quando_supabase_esta_fora(client, use_settings, mock_supabase):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")

    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("sem rede", request=request)

    mock_supabase(handler)

    response = client.get("/health/ready")

    assert response.status_code == 503
