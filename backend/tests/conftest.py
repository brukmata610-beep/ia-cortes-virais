import httpx
import pytest
from fastapi.testclient import TestClient

from app.core import http_client
from app.core.config import Settings, get_settings
from app.main import app


@pytest.fixture
def make_settings():
    """Cria um Settings isolado: ignora o .env e as variáveis do computador."""

    def _make(**overrides) -> Settings:
        values = {
            "supabase_url": "",
            "supabase_anon_key": "",
            "supabase_service_role_key": "",
        }
        values.update(overrides)
        return Settings(_env_file=None, **values)

    return _make


@pytest.fixture
def client():
    with TestClient(app) as test_client:
        yield test_client
    app.dependency_overrides.clear()


@pytest.fixture
def use_settings(make_settings):
    """Troca as configurações da API durante o teste."""

    def _apply(**overrides) -> None:
        settings = make_settings(**overrides)
        app.dependency_overrides[get_settings] = lambda: settings

    return _apply


@pytest.fixture
def mock_supabase(monkeypatch):
    """Substitui as chamadas reais ao Supabase por uma função falsa de teste."""

    def _install(handler) -> None:
        monkeypatch.setattr(
            http_client,
            "build_http_client",
            lambda: httpx.AsyncClient(transport=httpx.MockTransport(handler)),
        )

    return _install
