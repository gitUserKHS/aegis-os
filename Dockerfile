# Stage 1: Build AegisOS (Hardened Lightweight Linux Desktop ISO & VHD)
FROM alpine:3.20 AS builder
RUN apk add --no-cache apk-tools alpine-keys squashfs-tools syslinux xorriso \
    python3 curl kmod fontconfig
WORKDIR /src
RUN mkdir -p /src/assets && \
    curl -fsSL -o /src/assets/NanumGothic-Regular.ttf \
    https://raw.githubusercontent.com/google/fonts/main/ofl/nanumgothic/NanumGothic-Regular.ttf
COPY scripts ./scripts
COPY overlay ./overlay
RUN sed -i 's/\r$//' /src/scripts/*.sh && chmod +x /src/scripts/*.sh /src/scripts/*.py && \
    /src/scripts/build_os.sh

# Stage 2: Minimal QEMU + noVNC Web GUI Runtime
FROM alpine:3.20
RUN apk add --no-cache qemu-system-x86_64 novnc websockify tini bash python3
WORKDIR /os
COPY --from=builder /out/aegis-os.iso /os/aegis-os.iso
COPY --from=builder /out/build-report.txt /os/build-report.txt
COPY docker/novnc-index.html /usr/share/novnc/index.html
COPY docker/entrypoint.sh /os/entrypoint.sh
RUN sed -i 's/\r$//' /os/entrypoint.sh && chmod +x /os/entrypoint.sh

EXPOSE 6080 5900
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/os/entrypoint.sh"]
