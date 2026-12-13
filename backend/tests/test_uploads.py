import pytest

from app.api.projects import get_admin_client
from app.core.security import AuthUser, get_current_user
from app.main import app
from app.services import storage

PROJECT_ID = "22222222-2222-2222-2222-222222222222"
SIZE = 40 * 1024 * 1024  # 40 MB = 3 partes de 16 MB
STORAGE_SETTINGS = {
    "storage_endpoint_url": "https://s3.example.com",
    "storage_region": "us-east-005",
    "storage_bucket": "bucket-teste",
    "storage_access_key_id": "id-teste",
    "storage_secret_access_key": "segredo-teste",
}


class FakeResponse:
    def __init__(self, data):
        self.data = data


class FakeRpc:
    def __init__(self, outcome):
        self._outcome = outcome

    def execute(self):
        if isinstance(self._outcome, Exception):
            raise self._outcome
        return FakeResponse(self._outcome)


class FakeDb:
    """Banco de mentira: cada função devolve o resultado combinado no teste."""

    def __init__(self, handlers):
        self.handlers = handlers
        self.calls = []

    def rpc(self, name, params):
        self.calls.append((name, params))
        outcome = self.handlers.get(name)
        if callable(outcome):
            outcome = outcome(params)
        return FakeRpc(outcome)

    def names(self):
        return [name for name, _ in self.calls]


def project_row(**overrides):
    row = {
        "id": PROJECT_ID,
        "user_id": "user-1",
        "status": "uploading",
        "source_key": "sources/user-1/p/original.mp4",
        "source_upload_id": "upload-1",
        "source_size_bytes": SIZE,
        "cancel_requested": False,
    }
    row.update(overrides)
    return row


@pytest.fixture
def fake_db():
    def _install(handlers):
        db = FakeDb(handlers)
        app.dependency_overrides[get_admin_client] = lambda: db
        return db

    return _install


@pytest.fixture
def logged_in():
    app.dependency_overrides[get_current_user] = lambda: AuthUser(
        id="user-1", email="a@exemplo.com"
    )


@pytest.fixture
def storage_on(use_settings):
    use_settings(**STORAGE_SETTINGS)


def create_body(**overrides):
    body = {"title": "Minha live", "filename": "live.mp4", "size_bytes": SIZE}
    body.update(overrides)
    return body


# ---------- Criar projeto ----------


def test_criar_projeto_sem_login_retorna_401(client):
    response = client.post("/projects", json=create_body())

    assert response.status_code == 401


def test_criar_projeto_ok(client, logged_in, storage_on, fake_db, monkeypatch):
    db = fake_db(
        {
            "create_upload_project": [project_row()],
            "set_project_upload_id": True,
        }
    )
    monkeypatch.setattr(
        storage, "create_multipart_upload", lambda settings, key, content_type=None: "up-1"
    )

    response = client.post("/projects", json=create_body())

    assert response.status_code == 201
    body = response.json()
    assert body["part_size_bytes"] == 16 * 1024 * 1024
    assert body["part_count"] == 3
    criar = dict(db.calls)["create_upload_project"]
    assert criar["p_key"].startswith("sources/user-1/")
    assert criar["p_key"].endswith("/original.mp4")
    assert criar["p_user"] == "user-1"
    assert criar["p_max_active"] == 2


def test_criar_projeto_com_formato_invalido_retorna_400(
    client, logged_in, storage_on, fake_db
):
    fake_db({})

    response = client.post("/projects", json=create_body(filename="virus.exe"))

    assert response.status_code == 400


def test_criar_projeto_grande_demais_retorna_413(client, logged_in, storage_on, fake_db):
    fake_db({})

    response = client.post("/projects", json=create_body(size_bytes=3 * 1024**3))

    assert response.status_code == 413


def test_criar_projeto_no_limite_de_ativos_retorna_409(
    client, logged_in, storage_on, fake_db
):
    fake_db({"create_upload_project": []})

    response = client.post("/projects", json=create_body())

    assert response.status_code == 409


def test_criar_projeto_sem_armazenamento_retorna_503(client, logged_in, use_settings, fake_db):
    use_settings()
    fake_db({})

    response = client.post("/projects", json=create_body())

    assert response.status_code == 503


def test_criar_projeto_descarta_o_projeto_se_o_armazenamento_falhar(
    client, logged_in, storage_on, fake_db, monkeypatch
):
    from botocore.exceptions import ClientError

    db = fake_db(
        {
            "create_upload_project": [project_row()],
            "request_project_cancel": "canceled",
        }
    )

    def falha(settings, key, content_type=None):
        raise ClientError(
            {"Error": {"Code": "InternalError", "Message": "x"}}, "CreateMultipartUpload"
        )

    monkeypatch.setattr(storage, "create_multipart_upload", falha)

    response = client.post("/projects", json=create_body())

    assert response.status_code == 502
    assert "request_project_cancel" in db.names()


# ---------- Link de cada parte ----------


def test_link_da_parte_ok(client, logged_in, storage_on, fake_db, monkeypatch):
    fake_db({"get_upload_project": [project_row()]})
    monkeypatch.setattr(
        storage,
        "presign_part_url",
        lambda settings, key, upload_id, part_number, expires_in: (
            f"https://s3.example.com/{key}?partNumber={part_number}&uploadId={upload_id}"
        ),
    )

    response = client.get(f"/projects/{PROJECT_ID}/upload/parts/2")

    assert response.status_code == 200
    body = response.json()
    assert body["part_number"] == 2
    assert "partNumber=2" in body["url"]
    assert body["expires_in_seconds"] == 3600


def test_link_de_parte_inexistente_retorna_400(client, logged_in, storage_on, fake_db):
    fake_db({"get_upload_project": [project_row()]})

    response = client.get(f"/projects/{PROJECT_ID}/upload/parts/4")

    assert response.status_code == 400


def test_link_de_projeto_de_outro_usuario_retorna_404(
    client, logged_in, storage_on, fake_db
):
    fake_db({"get_upload_project": []})

    response = client.get(f"/projects/{PROJECT_ID}/upload/parts/1")

    assert response.status_code == 404


def test_link_com_projeto_que_nao_esta_enviando_retorna_409(
    client, logged_in, storage_on, fake_db
):
    fake_db({"get_upload_project": [project_row(status="queued")]})

    response = client.get(f"/projects/{PROJECT_ID}/upload/parts/1")

    assert response.status_code == 409


# ---------- Concluir upload ----------

PARTS = {
    "parts": [
        {"part_number": 1, "etag": '"a"'},
        {"part_number": 2, "etag": '"b"'},
        {"part_number": 3, "etag": '"c"'},
    ]
}


def test_concluir_upload_ok(client, logged_in, storage_on, fake_db, monkeypatch):
    fake_db(
        {
            "get_upload_project": [project_row()],
            "enqueue_project": "enqueued",
        }
    )
    juntadas = []
    monkeypatch.setattr(
        storage,
        "complete_multipart_upload",
        lambda settings, key, upload_id, parts: juntadas.append((key, upload_id, parts)),
    )
    monkeypatch.setattr(storage, "get_object_size", lambda settings, key: SIZE)

    response = client.post(f"/projects/{PROJECT_ID}/upload/complete", json=PARTS)

    assert response.status_code == 200
    assert response.json()["status"] == "queued"
    assert juntadas == [
        (
            "sources/user-1/p/original.mp4",
            "upload-1",
            [(1, '"a"'), (2, '"b"'), (3, '"c"')],
        )
    ]


def test_concluir_upload_com_partes_faltando_retorna_400(
    client, logged_in, storage_on, fake_db
):
    fake_db({"get_upload_project": [project_row()]})

    response = client.post(
        f"/projects/{PROJECT_ID}/upload/complete",
        json={"parts": PARTS["parts"][:2]},
    )

    assert response.status_code == 400


def test_concluir_upload_com_tamanho_diferente_apaga_o_arquivo(
    client, logged_in, storage_on, fake_db, monkeypatch
):
    db = fake_db(
        {
            "get_upload_project": [project_row()],
            "request_project_cancel": "canceled",
        }
    )
    apagados = []
    monkeypatch.setattr(
        storage, "complete_multipart_upload", lambda settings, key, upload_id, parts: None
    )
    monkeypatch.setattr(storage, "get_object_size", lambda settings, key: SIZE - 1)
    monkeypatch.setattr(
        storage, "delete_object", lambda settings, key: apagados.append(key)
    )

    response = client.post(f"/projects/{PROJECT_ID}/upload/complete", json=PARTS)

    assert response.status_code == 409
    assert apagados == ["sources/user-1/p/original.mp4"]
    assert "request_project_cancel" in db.names()


# ---------- Cancelar durante o upload ----------


def test_cancelar_apaga_o_upload_parcial(
    client, logged_in, storage_on, fake_db, monkeypatch
):
    fake_db(
        {
            "request_project_cancel": "canceled",
            "get_upload_project": [project_row()],
        }
    )
    abortados = []
    monkeypatch.setattr(
        storage,
        "abort_multipart_upload",
        lambda settings, key, upload_id: abortados.append((key, upload_id)),
    )

    response = client.post(f"/projects/{PROJECT_ID}/cancel")

    assert response.status_code == 200
    assert response.json()["status"] == "canceled"
    assert abortados == [("sources/user-1/p/original.mp4", "upload-1")]
