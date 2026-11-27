# AegisOS (`이지스OS`) v1.0 — 최적화·보안·경량화 리눅스 OS

**AegisOS**는 실제 **Linux 6.6 LTS 커널**과 **musl + BusyBox + Xorg + Openbox + GTK3**를 기반으로, **최적화(Optimization) · 보안(Security) · 경량화(Lightweight)** 3대 원칙을 충족하도록 설계한 데스크톱 운영체제입니다.

---

## 3대 핵심 설계

### 1. 경량화 (Lightweight)
- **커널 모듈 프루닝 (`prune_modules.py`)**: `modules.dep` 의존성 그래프를 추적하여 VM/데스크톱/방화벽/스토리지에 필요한 드라이버만 남기고 수백 MB의 불필요한 모듈을 제거합니다.
- **초경량 유저랜드**: `systemd` 없이 custom PID 1 (`/sbin/aegis-init`), `musl`, `BusyBox`, `Openbox`, `tint2`, `NanumGothic` + `JetBrains Mono`로 구성하여 부팅 ISO를 ~100 MB대 내외로 압축했습니다.
- **zstd SquashFS (level 19)**: 루트 파일시스템을 고압축 zstd 이미지로 패키징합니다.

### 2. 최적화 (Optimization)
- **`zram0` 압축 스왑**: 물리 RAM의 50%를 `zstd` 실시간 압축 스왑으로 활성화해 512 MB~1 GB 환경에서도 쾌적하게 동작합니다.
- **초고속 커스텀 부팅**: `initramfs` → `RO SquashFS + tmpfs OverlayFS` → `aegis-init` → `Xorg` 순으로 불필요한 데몬 없이 빠르게 데스크톱을 띄웁니다.
- **최소 백그라운드 상주**: 열린 TCP/UDP 수신 데몬이 0개이며 CPU/메모리 점유율이 극도로 낮습니다.

### 3. 보안 하드닝 (Security Hardening — 10항목 실시간 검증)
1. **불변 읽기 전용 루트**: 핵심 시스템이 `ro` SquashFS(`/mnt/squash`)에 고정되어 시스템 파일 변조가 불가능합니다(재부팅 시 휘발).
2. **`/tmp`, `/dev/shm` 실행 차단**: `noexec,nosuid,nodev` 마운트.
3. **`/proc` 프로세스 격리**: `hidepid=2`로 일반 사용자가 타 프로세스/커널 정보를 훔쳐보지 못하게 차단.
4. **커널 부팅 하드닝**: `slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 pti=on vsyscall=none debugfs=off`.
5. **Sysctl 커널/네트워크 방어**: `kptr_restrict=2`, `dmesg_restrict=1`, `randomize_va_space=2`, `unprivileged_bpf_disabled=1`, `yama.ptrace_scope=2`, `tcp_syncookies=1`, `rp_filter=1`.
6. **`nftables` 기본 차단 방화벽**: `input`/`forward` 기본 `drop`, 로컬(`lo`) 및 기존 응답(`established,related`)만 허용.
7. **수신 포트 제로화**: 외부에 노출된 리스닝 포트 `0개`.
8. **최소 권한 모델**: 비특권 사용자(`aegis`, UID `1000`)로 데스크톱 실행, `root` 계정 잠금, `doas`는 읽기 전용 감사 명령(`aegis-audit-root`)만 예외 허용, 불필요한 SUID 제거.
9. **Bubblewrap 앱 샌드박스 (`aegis-sandbox`)**: 브라우저(`dillo`), 편집기(`mousepad`), 격리 쉘을 `CapEff=0` + 별도 PID/IPC/UTS 네임스페이스 + 읽기 전용 시스템 바인드로 실행.
10. **Xorg TCP 차단 + 부팅별 랜덤 Xauthority**: `-nolisten tcp` 적용.

---

## 실행 방법 (Windows 11)

### 방법 1: Docker 웹 GUI 실행 (권장 — 별도 VM 설치 불필요)
```powershell
cd C:\프로그래밍_프로젝트\운영체제\aegis-os
.\run-docker.ps1
```
- 브라우저에서 http://localhost:6080 으로 접속하면 부팅된 AegisOS 데스크톱과 **AegisOS 보안·최적화 센터**를 즉시 조작할 수 있습니다.

### 방법 2: 네이티브 VM 이미지 빌드 & 실행 (QEMU / Hyper-V / VirtualBox)
1. **ISO 및 VHD 이미지 추출 빌드**:
   ```powershell
   cd C:\프로그래밍_프로젝트\운영체제\aegis-os
   .\build.ps1
   ```
   생성 결과: `build\aegis-os.iso`, `build\aegis-os.vhd`, `build\build-report.txt`
2. **QEMU로 부팅**:
   ```powershell
   .\run-vm.ps1 -InstallQemu   # ISO 부팅
   .\run-vm.ps1 -UseVhd         # Fixed VHD 부팅
   ```
3. **Hyper-V / VirtualBox 부팅**:
   - **Hyper-V (1세대 VM)**: 기존 디스크로 `build\aegis-os.vhd` 연결 (또는 DVD 드라이브에 `build\aegis-os.iso` 마운트) 후 시작.
   - **VirtualBox**: 새 VM (`Linux 2.6/3.x/4.x/6.x 64-bit`) 생성 후 `build\aegis-os.vhd` 또는 `build\aegis-os.iso` 연결 후 시작.
