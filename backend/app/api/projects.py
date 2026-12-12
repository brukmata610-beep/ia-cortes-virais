import logging
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.core.config import Settings, get_settings
from app.core.security import AuthUser, get_current_user
from app.db.supabase import SupabaseNotConfiguredError, get_supabase_admin

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/projects", tags=["projects"])

_CANCEL_MESSAGES = {
    "canceled": "Projeto cancelado.",
    "cancel_requested": (
        "Cancelamento solicitado. O processamento será interrompido em instantes."
    ),
}


class CancelResponse(BaseModel):
    status: str
    message: str


def get_admin_client(settings: Settings = Depends(get_settings)) -> Any:
    """Cliente do Supabase com a chave secreta (somente no servidor)."""
    try:
        return get_supabase_admin(settings)
    except SupabaseNotConfiguredError as exc:
        logger.error("%s", exc)
        raise HTTPException(
            status_code=503,
            detail="Servidor sem configuração do banco de dados.",
        ) from exc


@router.post("/{project_id}/cancel", response_model=CancelResponse)
def cancel_project(
    project_id: UUID,
    user: AuthUser = Depends(get_current_user),
    db: Any = Depends(get_admin_client),
) -> CancelResponse:
    """Cancela um projeto do usuário logado.

    Na fila: cancela na hora. Em processamento: marca o cancelamento e o
    worker interrompe na próxima checagem.
    """
    try:
        response = db.rpc(
            "request_project_cancel",
            {"p_project": str(project_id), "p_user": user.id},
        ).execute()
    except Exception as exc:  # noqa: BLE001 - qualquer falha do banco vira 502
        logger.exception("Falha ao cancelar o projeto %s", project_id)
        raise HTTPException(
            status_code=502,
            detail="Não foi possível cancelar o projeto agora. Tente novamente.",
        ) from exc

    result = response.data
    if isinstance(result, list) and len(result) == 1:
        result = result[0]

    if result == "not_found":
        raise HTTPException(status_code=404, detail="Projeto não encontrado.")
    if result == "already_finished":
        raise HTTPException(status_code=409, detail="Este projeto já foi finalizado.")
    if result in _CANCEL_MESSAGES:
        return CancelResponse(status=result, message=_CANCEL_MESSAGES[result])

    logger.error("Resposta inesperada de request_project_cancel: %r", result)
    raise HTTPException(status_code=502, detail="Resposta inesperada do banco de dados.")
