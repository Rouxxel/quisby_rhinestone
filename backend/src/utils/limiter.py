"""
#############################################################################
### Limiter element file
###
### @file limiter.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Shared SlowAPI limiter. Per-endpoint limits come from the centralized JSON
configuration (``endpoints.<name>.request_limit`` / ``unit_of_time_for_limit``).
"""

# Third-party imports
from slowapi import Limiter
from slowapi.util import get_remote_address

# Shared rate limiter instance keyed by client address
limiter = Limiter(key_func=get_remote_address)
