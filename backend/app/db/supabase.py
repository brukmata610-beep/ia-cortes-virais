from functools import lru_cache

from supabase import Client, create_client

from app.core.config import Settings, get_settings


class SupabaseNotConfiguredError(RuntimeError):
    """Faltam SUPABASE_URL e/ou SUPABASE_SERVICE_ROLE_KEY no servidor."""


@lru_cache
def _build_admin_client(url: str, service_role_key: str) -> Client:
    return create_client(url, service_role_key)


def get_supabase_admin(settings: Settings | None = None) -> Client:
    """Cliente do Supabase com a chave secreta. Usar SOMENTE no servidor."""
    settings = settings or get_settings()
    if not (settings.supabase_url and settings.supabase_service_role_key):
        raise SupabaseNotConfiguredError(
            "Defina SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY para usar o banco no servidor."
        )
    return _build_admin_client(settings.supabase_url, settings.supabase_service_role_key)
