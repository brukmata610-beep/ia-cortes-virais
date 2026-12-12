import logging

import httpx
from fastapi import APIRouter, Depends, HTTPException

from app.core import http_client
from app.core.config import Settings, get_settings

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
