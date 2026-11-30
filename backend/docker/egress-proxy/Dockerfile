#############################################################################
### Quisby-Rhinestone egress proxy
### Squid forward proxy enforcing the destination policy at the network layer,
### independently of the worker's application-level checks.
#############################################################################

FROM ubuntu:24.04

RUN apt-get update \
    && apt-get install -y --no-install-recommends squid \
    && rm -rf /var/lib/apt/lists/*

COPY squid.conf /etc/squid/squid.conf

# Validate the configuration at build time
RUN squid -k parse -f /etc/squid/squid.conf

# Squid runs unprivileged on an unprivileged port; writable paths are tmpfs mounts
USER proxy

EXPOSE 3128

CMD ["squid", "-N", "-f", "/etc/squid/squid.conf"]
