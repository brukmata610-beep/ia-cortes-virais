import logging

import httpx
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

from app.core import http_client
from app.core.config import Settings, get_settings

logger = logging.getLogger(__name__)

bearer_scheme = HTTPBearer(auto_error=False)

_WWW_AUTHENTICATE = {"WWW-Authenticate": "Bearer"}


class AuthUser(BaseModel):
    id: str
    email: str | None = None


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    settings: Settings = Depends(get_settings),
) -> AuthUser:
    """Valida o token do Supabase perguntando ao próprio Supabase Auth.

    Assim não dependemos de segredo JWT nem do tipo de assinatura do projeto.
    """
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=401,
            detail="Token de acesso ausente.",
            headers=_WWW_AUTHENTICATE,
        )

    if not settings.supabase_configured:
        raise HTTPException(
            status_code=503,
            detail="Servidor sem configuração do Supabase.",
        )

    try:
        async with http_client.build_http_client() as client:
            response = await client.get(
                f"{settings.supabase_url}/auth/v1/user",
                headers={
                    "apikey": settings.supabase_anon_key,
                    "Authorization": f"Bearer {credentials.credentials}",
                },
            )
    except httpx.HTTPError as exc:
        logger.warning("Falha ao validar token no Supabase: %s", exc)
        raise HTTPException(
            status_code=503,
            detail="Não foi possível validar a sessão agora. Tente novamente.",
        ) from exc

    if response.status_code in (401, 403):
        raise HTTPException(
            status_code=401,
            detail="Sessão inválida ou expirada.",
            headers=_WWW_AUTHENTICATE,
        )

    if response.status_code != 200:
        logger.error("Supabase Auth respondeu %s ao validar token", response.status_code)
        raise HTTPException(status_code=502, detail="Erro ao validar a sessão.")

    try:
        data = response.json()
        return AuthUser(id=str(data["id"]), email=data.get("email"))
    except (ValueError, KeyError, TypeError) as exc:
        logger.error("Resposta inesperada do Supabase Auth: %s", exc)
        raise HTTPException(status_code=502, detail="Erro ao validar a sessão.") from exc
