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
