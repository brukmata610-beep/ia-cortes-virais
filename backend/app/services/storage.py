import logging
from typing import Any

import boto3
from botocore.config import Config

from app.core.config import Settings

logger = logging.getLogger(__name__)


class StorageNotConfiguredError(RuntimeError):
    """Faltam variáveis STORAGE_* no servidor."""


def build_s3_client(settings: Settings) -> Any:
    """Cria o cliente S3 (Backblaze B2 ou qualquer serviço compatível)."""
    if not settings.storage_configured:
        raise StorageNotConfiguredError(
            "Defina STORAGE_ENDPOINT_URL, STORAGE_REGION, STORAGE_BUCKET, "
            "STORAGE_ACCESS_KEY_ID e STORAGE_SECRET_ACCESS_KEY."
        )

    return boto3.client(
        "s3",
        endpoint_url=settings.storage_endpoint_url,
        region_name=settings.storage_region,
        aws_access_key_id=settings.storage_access_key_id,
        aws_secret_access_key=settings.storage_secret_access_key,
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
            retries={"max_attempts": 3, "mode": "standard"},
            connect_timeout=5,
            read_timeout=15,
            # Evita cabeçalhos extras que alguns serviços S3 ainda não aceitam.
            request_checksum_calculation="when_required",
            response_checksum_validation="when_required",
        ),
    )


def check_storage(settings: Settings) -> None:
    """Confere se as chaves e o bucket funcionam (lista no máximo 1 arquivo)."""
    client = build_s3_client(settings)
    client.list_objects_v2(Bucket=settings.storage_bucket, MaxKeys=1)


def create_multipart_upload(
    settings: Settings, key: str, content_type: str | None = None
) -> str:
    """Inicia um upload em partes e devolve o identificador do upload."""
    client = build_s3_client(settings)
    params: dict[str, Any] = {"Bucket": settings.storage_bucket, "Key": key}
    if content_type:
        params["ContentType"] = content_type
    return client.create_multipart_upload(**params)["UploadId"]


def presign_part_url(
    settings: Settings, key: str, upload_id: str, part_number: int, expires_in: int
) -> str:
    """Gera o link temporário para o app enviar uma parte direto ao armazenamento."""
    client = build_s3_client(settings)
    return client.generate_presigned_url(
        "upload_part",
        Params={
            "Bucket": settings.storage_bucket,
            "Key": key,
            "UploadId": upload_id,
            "PartNumber": part_number,
        },
        ExpiresIn=expires_in,
    )


def complete_multipart_upload(
    settings: Settings, key: str, upload_id: str, parts: list[tuple[int, str]]
) -> None:
    """Junta as partes enviadas em um único arquivo."""
    client = build_s3_client(settings)
    client.complete_multipart_upload(
        Bucket=settings.storage_bucket,
        Key=key,
        UploadId=upload_id,
        MultipartUpload={
            "Parts": [
                {"PartNumber": number, "ETag": etag} for number, etag in sorted(parts)
            ]
        },
    )


def get_object_size(settings: Settings, key: str) -> int:
    """Tamanho, em bytes, do arquivo que está no armazenamento."""
    client = build_s3_client(settings)
    response = client.head_object(Bucket=settings.storage_bucket, Key=key)
    return int(response["ContentLength"])


def abort_multipart_upload(settings: Settings, key: str, upload_id: str) -> None:
    """Cancela um upload em partes e descarta o que já foi enviado."""
    client = build_s3_client(settings)
    client.abort_multipart_upload(
        Bucket=settings.storage_bucket, Key=key, UploadId=upload_id
    )


def delete_object(settings: Settings, key: str) -> None:
    """Apaga um arquivo do armazenamento."""
    client = build_s3_client(settings)
    client.delete_object(Bucket=settings.storage_bucket, Key=key)
    
