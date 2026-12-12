import pytest

from app.api.projects import get_admin_client
from app.core.security import AuthUser, get_current_user
from app.main import app

PROJECT_ID = "11111111-1111-1111-1111-111111111111"
CANCEL_URL = f"/projects/{PROJECT_ID}/cancel"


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


class FakeClient:
    """Banco de mentira: guarda as chamadas e devolve o resultado combinado."""

    def __init__(self, outcome):
        self.outcome = outcome
        self.calls = []

    def rpc(self, name, params):
        self.calls.append((name, params))
        return FakeRpc(self.outcome)


@pytest.fixture
def fake_db():
    def _install(outcome):
        fake = FakeClient(outcome)
        app.dependency_overrides[get_admin_client] = lambda: fake
        return fake

    return _install


@pytest.fixture
def logged_in():
    app.dependency_overrides[get_current_user] = lambda: AuthUser(
        id="user-1", email="a@exemplo.com"
    )


def test_cancelar_sem_login_retorna_401(client):
    response = client.post(CANCEL_URL)

    assert response.status_code == 401


def test_cancelamento_imediato(client, logged_in, fake_db):
    fake = fake_db("canceled")

    response = client.post(CANCEL_URL)

    assert response.status_code == 200
    assert response.json()["status"] == "canceled"
    assert fake.calls == [
        ("request_project_cancel", {"p_project": PROJECT_ID, "p_user": "user-1"})
    ]


def test_cancelamento_solicitado_quando_esta_processando(client, logged_in, fake_db):
    fake_db("cancel_requested")

    response = client.post(CANCEL_URL)

    assert response.status_code == 200
    assert response.json()["status"] == "cancel_requested"


def test_projeto_de_outro_usuario_retorna_404(client, logged_in, fake_db):
    fake_db("not_found")

    response = client.post(CANCEL_URL)

    assert response.status_code == 404


def test_projeto_ja_finalizado_retorna_409(client, logged_in, fake_db):
    fake_db("already_finished")

    response = client.post(CANCEL_URL)

    assert response.status_code == 409


def test_falha_do_banco_retorna_502(client, logged_in, fake_db):
    fake_db(RuntimeError("banco fora do ar"))

    response = client.post(CANCEL_URL)

    assert response.status_code == 502


def test_resposta_inesperada_do_banco_retorna_502(client, logged_in, fake_db):
    fake_db("algo-estranho")

    response = client.post(CANCEL_URL)

    assert response.status_code == 502


def test_id_invalido_retorna_422(client, logged_in, fake_db):
    fake_db("canceled")

    response = client.post("/projects/nao-e-um-uuid/cancel")

    assert response.status_code == 422


def test_sem_configuracao_do_banco_retorna_503(client, logged_in, use_settings):
    use_settings()

    response = client.post(CANCEL_URL)

    assert response.status_code == 503
