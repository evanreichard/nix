FROM ubuntu@sha256:b7521181b30c566b297c6b60a0a59124213353c05552c67c76285ffef2866486
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates tini libstdc++6 libgomp1 libatomic1 libnuma1 zlib1g \
    && rm -rf /var/lib/apt/lists/*
COPY control/ /opt/strata/control/
COPY runtime/ /opt/strata/engine/
COPY make_profile.py /opt/strata/control/tools/make_profile.py
ENV LD_LIBRARY_PATH=/opt/strata/engine \
    PATH=/opt/strata/control/python/bin:$PATH \
    HOME=/data/home XDG_STATE_HOME=/data/state XDG_CONFIG_HOME=/data/config \
    PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 PYTHONNOUSERSITE=1 \
    NVIDIA_VISIBLE_DEVICES=all NVIDIA_DRIVER_CAPABILITIES=compute,utility
RUN /opt/strata/control/python/bin/python3 -c 'import numpy, jinja2, regex, PIL' \
    && /opt/strata/engine/strata --version \
    && test -f /opt/strata/control/tools/qwen4_split_gguf.py \
    && test -f /opt/strata/control/third_party/strata-gguf-py/gguf/__init__.py
LABEL org.opencontainers.image.source="https://github.com/Niko1221/Strata" \
      org.opencontainers.image.version="0.2.29-q4-lite-0.1.77" \
      org.opencontainers.image.revision="3f72fa282604d2405e00a73c928c5076bc0c0df0" \
      io.reichard.strata.engine-sha256="d158125045a892f4e403f633b00c272c32ff5de99dbc5c36f4581b9a098c7c41" \
      io.reichard.strata.control-sha256="211d41214fe31399e2e84acf320ce56c974bf5eb5c000853a5e55165f6c9bc82"
WORKDIR /data
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/opt/strata/control/python/bin/python3", "/opt/strata/control/serve/server.py", "--engine", "strata", "--config", "/data/run.json", "--host", "0.0.0.0", "--port", "8080", "--offline", "--no-api-key"]
