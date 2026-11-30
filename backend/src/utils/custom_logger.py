"""
#############################################################################
### Custom logger file
###
### @file custom_logger.py
### @author Sebastian Russo
### @date 2025
#############################################################################

This module initializes the shared application logger using the centralized
logging configuration (level, directory, file name, file logging toggle).
"""

# Native imports
import datetime
import logging
import sys
import time
from pathlib import Path

# Other files imports
from src.core_specs.configuration.config_loader import LoggingSettings, settings

"""CONFIGURATION-----------------------------------------------------------"""
# Map configuration level names to logging module levels
LOG_LEVELS = {
    "critical": logging.CRITICAL,
    "error": logging.ERROR,
    "warning": logging.WARNING,
    "info": logging.INFO,
    "debug": logging.DEBUG,
    "notset": logging.NOTSET,
}

LOG_FORMAT = logging.Formatter(
    fmt="%(asctime)s.%(msecs)03dZ | %(levelname)s | %(message)s",
    datefmt="%Y-%m-%dT%H:%M:%S",
)
# Timestamps are emitted in UTC to match the trailing "Z"
LOG_FORMAT.converter = time.gmtime


"""METHODS-----------------------------------------------------------"""


def build_logger(logging_settings: LoggingSettings) -> tuple[logging.Logger, Path | None]:
    """
    Create the application logger with console and optional file handlers.

    Parameters:
        logging_settings (LoggingSettings): Validated logging configuration.

    Returns:
        tuple: The configured logger and the log file path (``None`` if file
        logging is disabled or unavailable).
    """
    logger = logging.getLogger(logging_settings.log_file_name)
    logger.setLevel(LOG_LEVELS[logging_settings.logging_level])
    logger.propagate = False

    if logger.handlers:
        return logger, None

    console_handler = logging.StreamHandler(sys.stdout)
    console_handler.setFormatter(LOG_FORMAT)
    logger.addHandler(console_handler)

    log_file: Path | None = None
    if logging_settings.file_logging_enabled:
        try:
            directory = logging_settings.directory
            directory.mkdir(parents=True, exist_ok=True)
            timestamp = datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H-%M-%S")
            log_file = directory / f"{logging_settings.log_file_name}_{timestamp}.log"
            file_handler = logging.FileHandler(log_file, encoding="utf-8")
            file_handler.setFormatter(LOG_FORMAT)
            logger.addHandler(file_handler)
        except OSError as exc:
            sys.stderr.write(f"ERROR: Failed to create log file in '{logging_settings.dir_name}': {exc}\n")
            sys.stderr.write("Continuing with console-only logging.\n")
            log_file = None
    return logger, log_file


def shutdown_logger() -> None:
    """Flush and close all handlers of the application logger."""
    for handler in log_handler.handlers[:]:
        try:
            handler.flush()
            handler.close()
        finally:
            log_handler.removeHandler(handler)


"""VARIABLES-----------------------------------------------------------"""
# Shared application logger
log_handler, LOG_FILE = build_logger(settings.logging)
