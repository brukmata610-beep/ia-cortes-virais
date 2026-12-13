from functools import lru_cache

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def _with_scheme(value: str) -> str:
    """Tira espaços e barra final e garante o https:// no começo."""
    value = value.strip().rstrip("/")
    if value and not value.startswith(("http://", "https://")):
        value = f"https://{value}"
    return value


class Settings(BaseSettings):
    """Configurações lidas das variáveis de ambiente (ou do arquivo .env)."""

    model_config = SettingsConfigDict(
        env_file=(".env", "../.env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "IA Cortes Virais API"
    app_version: str = "0.1.0"
    environment: str = "development"
    log_level: str = "INFO"

    supabase_url: str = ""
    supabase_anon_key: str = ""
    supabase_service_role_key: str = ""

    storage_endpoint_url: str = ""
    storage_region: str = ""
    storage_bucket: str = ""
    storage_access_key_id: str = ""
    storage_secret_access_key: str = ""

    # Limites do upload (protegem os 10 GB gratuitos do armazenamento)
    max_upload_bytes: int = 2 * 1024**3
    upload_part_size_bytes: int = 16 * 1024**2
    max_active_projects: int = 2
    presign_expires_seconds: int = 3600

    @field_validator("supabase_url", "storage_endpoint_url")
    @classmethod
    def _normalize_url(cls, value: str) -> str:
        return _with_scheme(value)

    @field_validator(
        "supabase_anon_key",
        "supabase_service_role_key",
        "storage_region",
        "storage_bucket",
        "storage_access_key_id",
        "storage_secret_access_key",
    )
    @classmethod
    def _strip_spaces(cls, value: str) -> str:
        return value.strip()

    @property
    def supabase_configured(self) -> bool:
        """True quando já dá para validar logins no Supabase."""
        return bool(self.supabase_url and self.supabase_anon_key)

    @property
    def storage_configured(self) -> bool:
        """True quando todas as variáveis do armazenamento estão preenchidas."""
        return bool(
            self.storage_endpoint_url
            and self.storage_region
            and self.storage_bucket
            and self.storage_access_key_id
            and self.storage_secret_access_key
        )


@lru_cache
def get_settings() -> Settings:
    return Settings()
