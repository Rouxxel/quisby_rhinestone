"""
#############################################################################
### Worker broker file
###
### @file broker.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Dramatiq broker shared by the API (producer) and the sandbox worker
(consumer). Messages carry only the analysis ID.

The API never imports the actor or the browser code; it enqueues messages by
actor name, so the public process stays free of browser dependencies.
"""

# Third-party imports
import redis
from dramatiq import Broker, Message
from dramatiq.brokers.redis import RedisBroker

# Other files imports
from src.core_specs.configuration.config_loader import RedisSettings

# Actor that performs the browser analysis (defined in src/worker/actors.py)
ANALYZE_URL_ACTOR = "analyze_url"


def build_broker(redis_settings: RedisSettings) -> RedisBroker:
    """
    Create the Redis-backed Dramatiq broker.

    The connection is lazy: nothing is contacted until a message is sent or
    consumed.
    """
    client = redis.Redis(
        host=redis_settings.host,
        port=redis_settings.port,
        db=redis_settings.db,
        password=redis_settings.password.get_secret_value() if redis_settings.password else None,
        socket_connect_timeout=redis_settings.socket_timeout_seconds,
        socket_timeout=redis_settings.socket_timeout_seconds,
    )
    return RedisBroker(client=client, namespace="quisby_rhinestone")  # type: ignore[no-untyped-call]


def build_analysis_message(queue_name: str, analysis_id: str) -> Message[object]:
    """Message instructing a worker to analyze ``analysis_id``."""
    return Message(queue_name=queue_name, actor_name=ANALYZE_URL_ACTOR, args=(analysis_id,), kwargs={}, options={})


def enqueue_analysis(broker: Broker, queue_name: str, analysis_id: str) -> None:
    """Declare the queue (idempotent) and enqueue an analysis message."""
    broker.declare_queue(queue_name)
    broker.enqueue(build_analysis_message(queue_name, analysis_id))
