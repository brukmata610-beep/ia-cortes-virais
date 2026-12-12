import httpx

SUPABASE_URL = "https://example.supabase.co"


def test_me_sem_token_retorna_401(client):
    response = client.get("/me")

    assert response.status_code == 401
    assert response.json()["error"]["status"] == 401


def test_me_sem_supabase_configurado_retorna_503(client, use_settings):
    use_settings()

    response = client.get("/me", headers={"Authorization": "Bearer qualquer"})

    assert response.status_code == 503


def test_me_com_token_valido_retorna_usuario(client, use_settings, mock_supabase):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")
    visto = {}

    def handler(request: httpx.Request) -> httpx.Response:
        visto["url"] = str(request.url)
        visto["authorization"] = request.headers.get("authorization")
        visto["apikey"] = request.headers.get("apikey")
        return httpx.Response(200, json={"id": "user-123", "email": "a@exemplo.com"})

    mock_supabase(handler)

    response = client.get("/me", headers={"Authorization": "Bearer token-abc"})

    assert response.status_code == 200
    assert response.json() == {"id": "user-123", "email": "a@exemplo.com"}
    assert visto["url"] == f"{SUPABASE_URL}/auth/v1/user"
    assert visto["authorization"] == "Bearer token-abc"
    assert visto["apikey"] == "anon"


def test_me_com_token_invalido_retorna_401(client, use_settings, mock_supabase):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")
    mock_supabase(lambda request: httpx.Response(401, json={"msg": "invalid JWT"}))

    response = client.get("/me", headers={"Authorization": "Bearer ruim"})

    assert response.status_code == 401


def test_me_retorna_503_quando_supabase_esta_fora(client, use_settings, mock_supabase):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")

    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("sem rede", request=request)

    mock_supabase(handler)

    response = client.get("/me", headers={"Authorization": "Bearer token"})

    assert response.status_code == 503


def test_me_retorna_502_quando_supabase_responde_algo_inesperado(
    client, use_settings, mock_supabase
):
    use_settings(supabase_url=SUPABASE_URL, supabase_anon_key="anon")
    mock_supabase(lambda request: httpx.Response(500, text="erro"))

    response = client.get("/me", headers={"Authorization": "Bearer token"})

    assert response.status_code == 502
