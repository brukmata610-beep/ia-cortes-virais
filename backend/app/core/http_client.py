import httpx


def build_http_client() -> httpx.AsyncClient:
    """Cria o cliente HTTP usado para falar com o Supabase.

    Fica em uma função separada para os testes poderem substituí-lo.
    """
    return httpx.AsyncClient(timeout=httpx.Timeout(10.0))
