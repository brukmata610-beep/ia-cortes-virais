import logging

import httpx
from botocore.exceptions import BotoCoreError, ClientError
from fastapi import APIRouter, Depends, HTTPException

from app.core import http_client
from app.core.config import Settings, get_settings
from app.services import storage

logger = logging.getLogger(__name__)

router = APIRouter(tags=["health"])


@router.get("/health")
async def health(settings: Settings = Depends(get_settings)) -> dict[str, str]:
    """Verifica se a API está no ar (não depende de serviços externos)."""
    return {
        "status": "ok",
        "service": settings.app_name,
        "version": settings.app_version,
        "environment": settings.environment,
    }


@router.get("/health/ready")
async def ready(settings: Settings = Depends(get_settings)) -> dict[str, str]:
    """Verifica se a API consegue alcançar o Supabase."""
    if not settings.supabase_configured:
        raise HTTPException(
            status_code=503,
            detail="Supabase não configurado: defina SUPABASE_URL e SUPABASE_ANON_KEY.",
        )

    try:
        async with http_client.build_http_client() as client:
            response = await client.get(
                f"{settings.supabase_url}/auth/v1/health",
                headers={"apikey": settings.supabase_anon_key},
            )
    except httpx.HTTPError as exc:
        logger.warning("Supabase inacessível: %s", exc)
        raise HTTPException(
            status_code=503,
            detail="Não foi possível alcançar o Supabase.",
        ) from exc

    if response.status_code != 200:
        raise HTTPException(
            status_code=503,
            detail=f"Supabase respondeu com status {response.status_code}.",
        )

    return {"status": "ready", "supabase": "ok"}


@router.get("/health/storage")
def storage_health(settings: Settings = Depends(get_settings)) -> dict[str, str]:
    """Verifica se as chaves e o bucket do armazenamento estão corretos."""
    if not settings.storage_configured:
        raise HTTPException(
            status_code=503,
            detail="Armazenamento não configurado: defina as variáveis STORAGE_*.",
        )

    try:
        storage.check_storage(settings)
    except (BotoCoreError, ClientError) as exc:
        logger.warning("Armazenamento inacessível: %s", exc)
        raise HTTPException(
            status_code=503,
            detail=(
                "Não foi possível acessar o armazenamento. "
                "Confira as chaves, o endpoint e o nome do bucket."
            ),
        ) from exc

    return {"status": "ready", "storage": "ok"}
