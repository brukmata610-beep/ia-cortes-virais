import pytest

from app.db.supabase import SupabaseNotConfiguredError, get_supabase_admin


def test_sem_chave_secreta_levanta_erro_claro(make_settings):
    settings = make_settings(supabase_url="https://example.supabase.co")

    with pytest.raises(SupabaseNotConfiguredError):
        get_supabase_admin(settings)


def test_sem_url_levanta_erro_claro(make_settings):
    settings = make_settings(supabase_service_role_key="segredo")

    with pytest.raises(SupabaseNotConfiguredError):
        get_supabase_admin(settings)
