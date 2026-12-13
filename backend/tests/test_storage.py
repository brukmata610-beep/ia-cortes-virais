import pytest
from botocore.exceptions import ClientError

from app.services import storage

STORAGE_SETTINGS = {
    "storage_endpoint_url": "https://s3.example.com",
    "storage_region": "us-east-005",
    "storage_bucket": "bucket-teste",
    "storage_access_key_id": "id-teste",
    "storage_secret_access_key": "segredo-teste",
}


class FakeS3:
    """Armazenamento de mentira: guarda as chamadas e pode simular um erro."""

    def __init__(self, error=None):
        self.error = error
        self.calls = []

    def list_objects_v2(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error
        return {"KeyCount": 0}


def test_storage_sem_configuracao_retorna_503(client, use_settings):
    use_settings()

    response = client.get("/health/storage")

    assert response.status_code == 503
    assert "STORAGE" in response.json()["error"]["message"]


def test_storage_ok(client, use_settings, monkeypatch):
    use_settings(**STORAGE_SETTINGS)
    fake = FakeS3()
    monkeypatch.setattr(storage, "build_s3_client", lambda settings: fake)

    response = client.get("/health/storage")

    assert response.status_code == 200
    assert response.json() == {"status": "ready", "storage": "ok"}
    assert fake.calls == [{"Bucket": "bucket-teste", "MaxKeys": 1}]


def test_storage_com_chave_invalida_retorna_503(client, use_settings, monkeypatch):
    use_settings(**STORAGE_SETTINGS)
    erro = ClientError(
        {"Error": {"Code": "InvalidAccessKeyId", "Message": "chave invalida"}},
        "ListObjectsV2",
    )
    monkeypatch.setattr(storage, "build_s3_client", lambda settings: FakeS3(erro))

    response = client.get("/health/storage")

    assert response.status_code == 503


def test_cliente_s3_usa_endpoint_e_regiao_configurados(make_settings):
    cliente = storage.build_s3_client(make_settings(**STORAGE_SETTINGS))

    assert cliente.meta.endpoint_url == "https://s3.example.com"
    assert cliente.meta.region_name == "us-east-005"


def test_cliente_s3_sem_configuracao_levanta_erro_claro(make_settings):
    with pytest.raises(storage.StorageNotConfiguredError):
        storage.build_s3_client(make_settings())


def test_endpoint_sem_https_ganha_o_prefixo_e_perde_a_barra(make_settings):
    settings = make_settings(
        storage_endpoint_url="s3.us-east-005.backblazeb2.com/",
        supabase_url="abc.supabase.co",
    )

    assert settings.storage_endpoint_url == "https://s3.us-east-005.backblazeb2.com"
    assert settings.supabase_url == "https://abc.supabase.co"


def test_storage_configured_exige_todas_as_variaveis(make_settings):
    assert make_settings().storage_configured is False
    assert make_settings(**STORAGE_SETTINGS).storage_configured is True
    incompleto = {**STORAGE_SETTINGS, "storage_bucket": ""}
    assert make_settings(**incompleto).storage_configured is False
