import logging
import os
from typing import Any
from uuid import UUID, uuid4

from botocore.exceptions import BotoCoreError, ClientError
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from app.core.config import Settings, get_settings
from app.core.security import AuthUser, get_current_user
from app.db.supabase import SupabaseNotConfiguredError, get_supabase_admin
from app.services import storage

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/projects", tags=["projects"])

ALLOWED_EXTENSIONS = {".mp4", ".mov", ".mkv", ".webm", ".m4v"}
CONTENT_TYPES = {
    ".mp4": "video/mp4",
    ".mov": "video/quicktime",
    ".mkv": "video/x-matroska",
    ".webm": "video/webm",
    ".m4v": "video/x-m4v",
}

_CANCEL_MESSAGES = {
    "canceled": "Projeto cancelado.",
    "cancel_requested": (
        "Cancelamento solicitado. O processamento será interrompido em instantes."
    ),
}


# ---------- Modelos ----------


class CancelResponse(BaseModel):
    status: str
    message: str


class CreateProjectRequest(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    filename: str = Field(min_length=1, max_length=255)
    size_bytes: int = Field(gt=0)


class CreateProjectResponse(BaseModel):
    project_id: str
    part_size_bytes: int
    part_count: int


class PartUrlResponse(BaseModel):
    part_number: int
    url: str
    expires_in_seconds: int


class PartInfo(BaseModel):
    part_number: int = Field(ge=1, le=10000)
    etag: str = Field(min_length=1, max_length=200)


class CompleteUploadRequest(BaseModel):
    parts: list[PartInfo] = Field(min_length=1)


class CompleteUploadResponse(BaseModel):
    status: str
    message: str


# ---------- Dependências e auxiliares ----------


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


def _ensure_storage(settings: Settings) -> None:
    if not settings.storage_configured:
        raise HTTPException(
            status_code=503,
            detail="Servidor sem configuração do armazenamento.",
        )


def _rpc(db: Any, name: str, params: dict[str, Any]) -> Any:
    try:
        return db.rpc(name, params).execute().data
    except Exception as exc:  # noqa: BLE001 - qualquer falha do banco vira 502
        logger.exception("Falha na função %s do banco", name)
        raise HTTPException(
            status_code=502,
            detail="Erro ao acessar o banco de dados. Tente novamente.",
        ) from exc


def _first_row(data: Any) -> dict[str, Any] | None:
    if isinstance(data, list) and data and isinstance(data[0], dict):
        return data[0]
    if isinstance(data, dict) and data.get("id"):
        return data
    return None


def _scalar(data: Any) -> Any:
    if isinstance(data, list) and len(data) == 1:
        return data[0]
    return data


def _part_count(size_bytes: int, part_size: int) -> int:
    return (size_bytes + part_size - 1) // part_size


def _format_gb(size_bytes: int) -> str:
    return f"{size_bytes / 1024**3:.1f} GB".replace(".", ",")


def _storage_error(exc: Exception) -> HTTPException:
    logger.warning("Falha no armazenamento: %s", exc)
    return HTTPException(
        status_code=502,
        detail="Não foi possível falar com o armazenamento. Tente novamente.",
    )


def _quietly(action: Any, *args: Any) -> None:
    """Executa uma limpeza sem deixar um erro dela derrubar a resposta."""
    try:
        action(*args)
    except Exception:  # noqa: BLE001
        logger.exception("Falha ao limpar o armazenamento")


def _discard_project(db: Any, project_id: UUID, user: AuthUser) -> None:
    """Encerra um projeto cujo upload não pôde continuar."""
    try:
        db.rpc(
            "request_project_cancel",
            {"p_project": str(project_id), "p_user": user.id},
        ).execute()
    except Exception:  # noqa: BLE001
        logger.exception("Falha ao descartar o projeto %s", project_id)


def _load_upload_project(db: Any, project_id: UUID, user: AuthUser) -> dict[str, Any]:
    row = _first_row(
        _rpc(
            db,
            "get_upload_project",
            {"p_project": str(project_id), "p_user": user.id},
        )
    )
    if row is None:
        raise HTTPException(status_code=404, detail="Projeto não encontrado.")
    return row


def _require_active_upload(row: dict[str, Any]) -> None:
    if (
        row.get("status") != "uploading"
        or not row.get("source_upload_id")
        or row.get("cancel_requested")
    ):
        raise HTTPException(
            status_code=409,
            detail="Este projeto não está recebendo upload.",
        )


def _cleanup_after_cancel(
    settings: Settings, db: Any, project_id: UUID, user: AuthUser
) -> None:
    """Apaga do armazenamento o que sobrou de um projeto cancelado."""
    if not settings.storage_configured:
        return
    try:
        row = _first_row(
            db.rpc(
                "get_upload_project",
                {"p_project": str(project_id), "p_user": user.id},
            )
            .execute()
            .data
        )
        if row is None:
            return
        key = row.get("source_key")
        upload_id = row.get("source_upload_id")
        if key and upload_id:
            storage.abort_multipart_upload(settings, key, upload_id)
        elif key:
            storage.delete_object(settings, key)
    except Exception:  # noqa: BLE001
        logger.exception("Falha ao limpar o armazenamento do projeto %s", project_id)


# ---------- Rotas ----------


@router.post("", response_model=CreateProjectResponse, status_code=201)
def create_project(
    body: CreateProjectRequest,
    user: AuthUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
    db: Any = Depends(get_admin_client),
) -> CreateProjectResponse:
    """Cria o projeto e inicia o upload do vídeo em partes."""
    _ensure_storage(settings)

    title = body.title.strip()
    if not title:
        raise HTTPException(status_code=400, detail="Informe um título.")

    extension = os.path.splitext(body.filename)[1].lower()
    if extension not in ALLOWED_EXTENSIONS:
        raise HTTPException(
            status_code=400,
            detail="Formato não aceito. Use MP4, MOV, MKV, WEBM ou M4V.",
        )

    if body.size_bytes > settings.max_upload_bytes:
        raise HTTPException(
            status_code=413,
            detail=(
                "O vídeo é maior que o limite de "
                f"{_format_gb(settings.max_upload_bytes)}."
            ),
        )

    project_id = uuid4()
    key = f"sources/{user.id}/{project_id}/original{extension}"

    created = _first_row(
        _rpc(
            db,
            "create_upload_project",
            {
                "p_id": str(project_id),
                "p_user": user.id,
                "p_title": title,
                "p_filename": body.filename,
                "p_size": body.size_bytes,
                "p_key": key,
                "p_max_active": settings.max_active_projects,
            },
        )
    )
    if created is None:
        raise HTTPException(
            status_code=409,
            detail=(
                f"Você já tem {settings.max_active_projects} projetos em andamento. "
                "Aguarde terminar ou cancele um deles."
            ),
        )

    try:
        upload_id = storage.create_multipart_upload(
            settings, key, CONTENT_TYPES[extension]
        )
    except (BotoCoreError, ClientError) as exc:
        _discard_project(db, project_id, user)
        raise _storage_error(exc) from exc

    try:
        saved = _scalar(
            _rpc(
                db,
                "set_project_upload_id",
                {
                    "p_project": str(project_id),
                    "p_user": user.id,
                    "p_upload_id": upload_id,
                },
            )
        )
    except HTTPException:
        _quietly(storage.abort_multipart_upload, settings, key, upload_id)
        _discard_project(db, project_id, user)
        raise

    if saved is not True:
        _quietly(storage.abort_multipart_upload, settings, key, upload_id)
        _discard_project(db, project_id, user)
        raise HTTPException(
            status_code=502,
            detail="Não foi possível iniciar o upload. Tente novamente.",
        )

    return CreateProjectResponse(
        project_id=str(project_id),
        part_size_bytes=settings.upload_part_size_bytes,
        part_count=_part_count(body.size_bytes, settings.upload_part_size_bytes),
    )


@router.get(
    "/{project_id}/upload/parts/{part_number}", response_model=PartUrlResponse
)
def get_part_url(
    project_id: UUID,
    part_number: int,
    user: AuthUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
    db: Any = Depends(get_admin_client),
) -> PartUrlResponse:
    """Gera o link temporário para enviar uma parte do vídeo."""
    _ensure_storage(settings)
    row = _load_upload_project(db, project_id, user)
    _require_active_upload(row)

    part_count = _part_count(
        int(row["source_size_bytes"]), settings.upload_part_size_bytes
    )
    if part_number < 1 or part_number > part_count:
        raise HTTPException(
            status_code=400,
            detail=f"Parte inválida. Este vídeo tem {part_count} partes.",
        )

    try:
        url = storage.presign_part_url(
            settings,
            row["source_key"],
            row["source_upload_id"],
            part_number,
            settings.presign_expires_seconds,
        )
    except (BotoCoreError, ClientError) as exc:
        raise _storage_error(exc) from exc

    return PartUrlResponse(
        part_number=part_number,
        url=url,
        expires_in_seconds=settings.presign_expires_seconds,
    )


@router.post("/{project_id}/upload/complete", response_model=CompleteUploadResponse)
def complete_upload(
    project_id: UUID,
    body: CompleteUploadRequest,
    user: AuthUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
    db: Any = Depends(get_admin_client),
) -> CompleteUploadResponse:
    """Junta as partes, confere o tamanho e coloca o projeto na fila."""
    _ensure_storage(settings)
    row = _load_upload_project(db, project_id, user)
    _require_active_upload(row)

    expected_size = int(row["source_size_bytes"])
    part_count = _part_count(expected_size, settings.upload_part_size_bytes)
    numbers = sorted(part.part_number for part in body.parts)
    if numbers != list(range(1, part_count + 1)):
        raise HTTPException(
            status_code=400,
            detail=f"Envie as {part_count} partes do vídeo, de 1 a {part_count}.",
        )

    key = row["source_key"]
    try:
        storage.complete_multipart_upload(
            settings,
            key,
            row["source_upload_id"],
            [(part.part_number, part.etag) for part in body.parts],
        )
        stored_size = storage.get_object_size(settings, key)
    except (BotoCoreError, ClientError) as exc:
        raise _storage_error(exc) from exc

    if stored_size != expected_size:
        _quietly(storage.delete_object, settings, key)
        _discard_project(db, project_id, user)
        raise HTTPException(
            status_code=409,
            detail="O arquivo recebido não confere com o tamanho informado. Envie novamente.",
        )

    result = _scalar(
        _rpc(
            db,
            "enqueue_project",
            {"p_project": str(project_id), "p_user": user.id},
        )
    )
    if result == "enqueued":
        return CompleteUploadResponse(
            status="queued",
            message="Upload concluído. O projeto entrou na fila de processamento.",
        )

    _quietly(storage.delete_object, settings, key)
    if result == "not_found":
        raise HTTPException(status_code=404, detail="Projeto não encontrado.")
    raise HTTPException(
        status_code=409,
        detail="Este projeto não está mais recebendo upload.",
    )


@router.post("/{project_id}/cancel", response_model=CancelResponse)
def cancel_project(
    project_id: UUID,
    user: AuthUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
    db: Any = Depends(get_admin_client),
) -> CancelResponse:
    """Cancela um projeto do usuário logado.

    Na fila ou enviando: cancela na hora e apaga o arquivo. Em processamento:
    marca o cancelamento e o worker interrompe na próxima checagem.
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

    if result == "canceled":
        _cleanup_after_cancel(settings, db, project_id, user)

    if result in _CANCEL_MESSAGES:
        return CancelResponse(status=result, message=_CANCEL_MESSAGES[result])

    logger.error("Resposta inesperada de request_project_cancel: %r", result)
    raise HTTPException(status_code=502, detail="Resposta inesperada do banco de dados.")
