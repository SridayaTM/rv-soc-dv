FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

# Base tools, system Icarus (used by cocotb), RISC-V compiler
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential git make gawk sed parallel sqlite3 curl wget ca-certificates \
    python3 python3-venv python3-pip iverilog gcc-riscv64-unknown-elf \
    && rm -rf /var/lib/apt/lists/*

# OSS CAD Suite (Verilator, Yosys, SymbiYosys, solvers), pinned by date and checksum
ARG OSS_DATE=2026-11-28
ARG OSS_TAG=20261128
ARG OSS_SHA256=4a5f4cab760e39f74fb8b50e4e31abca8db6072db6b34fcd45e164f9ecf2795e
RUN wget -q https://github.com/YosysHQ/oss-cad-suite-build/releases/download/${OSS_DATE}/oss-cad-suite-linux-x64-${OSS_TAG}.tgz \
    && echo "${OSS_SHA256}  oss-cad-suite-linux-x64-${OSS_TAG}.tgz" | sha256sum -c - \
    && tar -xzf oss-cad-suite-linux-x64-${OSS_TAG}.tgz -C /opt \
    && rm oss-cad-suite-linux-x64-${OSS_TAG}.tgz

# cocotb in a venv, versions pinned in requirements.txt
COPY requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install -r /tmp/requirements.txt

ENV PATH="/opt/oss-cad-suite/bin:/opt/venv/bin:${PATH}"
WORKDIR /work
CMD ["make", "smoke"]
