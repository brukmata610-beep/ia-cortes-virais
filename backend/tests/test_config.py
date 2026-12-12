def test_url_do_supabase_perde_a_barra_final_e_os_espacos(make_settings):
    settings = make_settings(supabase_url="  https://example.supabase.co/  ")

    assert settings.supabase_url == "https://example.supabase.co"


def test_supabase_configured_exige_url_e_chave_anon(make_settings):
    assert make_settings().supabase_configured is False
    assert make_settings(supabase_url="https://x.supabase.co").supabase_configured is False
    assert (
        make_settings(
            supabase_url="https://x.supabase.co", supabase_anon_key="anon"
        ).supabase_configured
        is True
    )
