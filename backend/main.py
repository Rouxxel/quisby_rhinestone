"""
#############################################################################
### Main backend file
###
### @file main.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Entry point of the Quisby-Rhinestone API. It builds the FastAPI application,
registers routers and the rate limiter, manages the Redis lifecycle, and
starts Uvicorn with the centralized network configuration when executed
directly.
"""

# Third-party imports
from dotenv import load_dotenv

# Environment variables must be loaded before the configuration is imported
load_dotenv()

# Native imports
from collections.abc import AsyncIterator  # noqa: E402
from contextlib import asynccontextmanager  # noqa: E402

# Third-party imports
import uvicorn  # noqa: E402
from fastapi import FastAPI  # noqa: E402
from slowapi.errors import RateLimitExceeded  # noqa: E402

# Other files imports
from src.api_endpoints.routers.health_router import router as health_router  # noqa: E402
from src.core_specs.configuration.config_loader import settings  # noqa: E402
from src.resources.cache.redis_client import redis_manager  # noqa: E402
from src.utils.custom_logger import LOG_FILE, log_handler  # noqa: E402
from src.utils.limiter import limiter  # noqa: E402
from src.utils.request_limiter import rate_limit_handler  # noqa: E402

"""LIFESPAN-----------------------------------------------------------"""


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    """Connect shared resources on startup and release them on shutdown."""
    log_handler.info("%s %s starting", settings.app.title, settings.app.version)
    if LOG_FILE is not None:
        log_handler.info("Writing logs to %s", LOG_FILE)
    await redis_manager.connect()
    yield
    await redis_manager.close()
    log_handler.info("%s shutting down", settings.app.title)


"""API APP-----------------------------------------------------------"""


def create_app() -> FastAPI:
    """
    Build the FastAPI application.

    Returns:
        FastAPI: Configured application instance.
    """
    application = FastAPI(
        lifespan=lifespan,
        title=settings.app.title,
        version=settings.app.version,
        description=settings.app.description,
    )

    # Rate limiting
    application.state.limiter = limiter
    application.add_exception_handler(RateLimitExceeded, rate_limit_handler)

    # Routers
    application.include_router(health_router)
    return application


app = create_app()


"""START SERVER-----------------------------------------------------------"""
if __name__ == "__main__":
    uvicorn.run(
        settings.network.uvicorn_app_reference,
        host=settings.network.host,
        port=settings.network.server_port,
        reload=settings.network.reload,
        workers=settings.network.workers,
        proxy_headers=settings.network.proxy_headers,
    )
