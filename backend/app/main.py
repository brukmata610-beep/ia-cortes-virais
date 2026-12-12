import logging

from fastapi import FastAPI

from app.api import health, me, projects
from app.core.config import get_settings
from app.core.errors import register_exception_handlers


def create_app() -> FastAPI:
    settings = get_settings()
    logging.basicConfig(
        level=settings.log_level.upper(),
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )

    is_production = settings.environment.lower() == "production"
    application = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        docs_url=None if is_production else "/docs",
        redoc_url=None,
        openapi_url=None if is_production else "/openapi.json",
    )

    register_exception_handlers(application)
    application.include_router(health.router)
    application.include_router(me.router)
    application.include_router(projects.router)
    return application


app = create_app()
