#!/usr/bin/env bash
# setup_nemo_env.sh — NVIDIA PhysicsNeMo conda environment setup
#
# Usage: bash setup_nemo_env.sh [OPTIONS]
#
#   --env-dir <path>   Conda env directory  (default: ~/work/env_conda/nemo)
#   --conda-sh <path>  Path to conda.sh     (auto-detected if not set)
#   --force            Remove and recreate env if it already exists
#   --dry-run          Print resolved configuration and exit
#   --help             Show this message
#
# Environment variables (overridden by CLI flags):
#   NEMO_ENV_DIR       Same as --env-dir
#   NEMO_CONDA_SH      Same as --conda-sh
set -euo pipefail

# ── Version constants (update here only) ─────────────────────────────────────
PYTHON_VER="3.11"
TORCH_VER="2.5.1"
TORCHVISION_VER="0.20.1"
TORCHAUDIO_VER="2.5.1"
CUDA_TAG="cu121"

# Derived
TORCH_FULL="${TORCH_VER}+${CUDA_TAG}"
TORCH_INDEX="https://download.pytorch.org/whl/${CUDA_TAG}"
PYG_WHEEL="https://data.pyg.org/whl/torch-${TORCH_FULL}.html"
PYPI="https://pypi.org/simple"

# ── Step 0: Configuration ─────────────────────────────────────────────────────

# Defaults (env vars first, then built-in)
ENV_DIR="${NEMO_ENV_DIR:-$HOME/work/env_conda/nemo}"
CONDA_SH="${NEMO_CONDA_SH:-}"
FORCE=0
DRY_RUN=0

# Parse CLI flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        --env-dir)  ENV_DIR="$2";   shift 2 ;;
        --conda-sh) CONDA_SH="$2";  shift 2 ;;
        --force)    FORCE=1;        shift   ;;
        --dry-run)  DRY_RUN=1;      shift   ;;
        --help)
            grep '^#' "$0" | grep -v '^#!/' | sed 's/^# \?//'
            exit 0
            ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

# Auto-detect conda.sh if not specified
if [[ -z "$CONDA_SH" ]]; then
    CONDA_SH_CANDIDATES=(
        "$HOME/miniconda3/etc/profile.d/conda.sh"
        "$HOME/anaconda3/etc/profile.d/conda.sh"
        "$HOME/miniforge3/etc/profile.d/conda.sh"
        "$HOME/mambaforge/etc/profile.d/conda.sh"
        "/opt/conda/etc/profile.d/conda.sh"
        "/usr/local/conda/etc/profile.d/conda.sh"
    )
    for candidate in "${CONDA_SH_CANDIDATES[@]}"; do
        if [[ -f "$candidate" ]]; then
            CONDA_SH="$candidate"
            break
        fi
    done
fi

LOG_FILE="$(pwd)/setup_nemo_env.log"

# ── Print banner ──────────────────────────────────────────────────────────────
echo "=========================================="
echo "  PhysicsNeMo Environment Setup"
echo "  $(date -Iseconds)"
echo "=========================================="
echo ""
echo "  ENV_DIR    : $ENV_DIR"
echo "  CONDA_SH   : ${CONDA_SH:-NOT FOUND}"
echo "  Python     : $PYTHON_VER"
echo "  PyTorch    : $TORCH_FULL"
echo "  CUDA tag   : $CUDA_TAG"
echo "  Force      : $( (( FORCE )) && echo yes || echo no )"
echo "  Log        : $LOG_FILE"
echo ""

if (( DRY_RUN )); then
    echo "[dry-run] Configuration printed. Exiting without changes."
    exit 0
fi

if [[ -z "$CONDA_SH" ]]; then
    echo "ERROR: conda.sh not found. Specify with --conda-sh or NEMO_CONDA_SH." >&2
    echo "  Searched:" >&2
    for c in "${CONDA_SH_CANDIDATES[@]}"; do echo "    $c" >&2; done
    exit 1
fi

if [[ ! -f "$CONDA_SH" ]]; then
    echo "ERROR: conda.sh not found at: $CONDA_SH" >&2
    exit 1
fi

# Start logging to file (append)
exec > >(tee -a "$LOG_FILE") 2>&1

# ── Step 1: Pre-flight (build tools) ─────────────────────────────────────────
echo "[1/7] Checking build tools..."

if ! command -v nvcc &>/dev/null; then
    echo "ERROR: nvcc not found. CUDA toolkit is required." >&2
    echo "  sudo apt-get install -y cuda-toolkit-12-1" >&2
    exit 1
fi
NVCC_VER=$(nvcc --version | grep -oP 'release \K[0-9]+\.[0-9]+')
NVCC_MAJOR=$(echo "$NVCC_VER" | cut -d. -f1)
if (( NVCC_MAJOR < 12 )); then
    echo "ERROR: nvcc $NVCC_VER < 12 (need CUDA 12.x for ${CUDA_TAG})." >&2
    exit 1
fi
echo "  nvcc : $NVCC_VER"

if ! command -v g++ &>/dev/null; then
    echo "ERROR: g++ not found." >&2
    echo "  sudo apt-get install -y build-essential" >&2
    exit 1
fi
echo "  g++  : $(g++ --version | head -1)"

echo "[1/7] Build tools OK."

# ── Step 2: GPU check ─────────────────────────────────────────────────────────
echo ""
echo "[2/7] Checking GPU environment..."

if ! command -v nvidia-smi &>/dev/null; then
    echo "ERROR: nvidia-smi not found. NVIDIA driver not installed." >&2
    exit 1
fi

nvidia-smi --query-gpu=name,driver_version,memory.total,compute_cap \
    --format=csv,noheader,nounits | while IFS=',' read -r name driver mem cap; do
    name=$(echo "$name" | xargs)
    driver=$(echo "$driver" | xargs)
    mem=$(echo "$mem" | xargs)
    cap=$(echo "$cap" | xargs)
    echo "  GPU     : $name"
    echo "  Driver  : $driver"
    echo "  VRAM    : ${mem} MiB"
    echo "  Compute : $cap"

    driver_major=$(echo "$driver" | cut -d. -f1)
    if (( driver_major < 450 )); then
        echo "ERROR: Driver $driver too old (need >= 450)." >&2
        exit 1
    fi
    if (( mem < 8000 )); then
        echo "  WARNING: VRAM ${mem} MiB < 8 GB — may OOM on large batch sizes."
    fi
done

echo "[2/7] GPU check passed."

# ── Step 3: Conda environment ─────────────────────────────────────────────────
echo ""
echo "[3/7] Setting up conda environment..."

# shellcheck disable=SC1090
source "$CONDA_SH"

if [[ -f "$ENV_DIR/bin/python" ]]; then
    if (( FORCE )); then
        echo "  --force: removing existing environment..."
        conda env remove --prefix "$ENV_DIR" --yes 2>/dev/null || true
        echo "  Creating new environment (python=$PYTHON_VER)..."
        conda create --prefix "$ENV_DIR" python="$PYTHON_VER" --yes
    else
        echo "  Environment already exists — skipping creation (use --force to recreate)."
    fi
else
    echo "  Creating environment (python=$PYTHON_VER)..."
    conda create --prefix "$ENV_DIR" python="$PYTHON_VER" --yes
fi

PIP="${ENV_DIR}/bin/pip"
PYTHON="${ENV_DIR}/bin/python"

echo "[3/7] Conda environment ready."

# ── Step 4: Install packages ──────────────────────────────────────────────────
echo ""
echo "[4/7] Installing packages..."

echo "  [4.1] Upgrading pip / setuptools / wheel..."
"$PIP" install --upgrade pip setuptools wheel --index-url "$PYPI"

echo "  [4.2] Installing numpy<2.0 (physicsnemo-sym compatibility)..."
"$PIP" install "numpy<2.0" --index-url "$PYPI"

echo "  [4.3] Installing PyTorch ${TORCH_FULL} + torchvision + torchaudio..."
"$PIP" install \
    "torch==${TORCH_FULL}" \
    "torchvision==${TORCHVISION_VER}+${CUDA_TAG}" \
    "torchaudio==${TORCHAUDIO_VER}+${CUDA_TAG}" \
    --index-url "$TORCH_INDEX"

echo "  [4.4] Installing Cython (required for physicsnemo-sym build)..."
"$PIP" install Cython --index-url "$PYPI"

echo "  [4.5] Installing nvidia-physicsnemo..."
"$PIP" install nvidia-physicsnemo --index-url "$PYPI"

echo "  [4.6] Installing nvidia-physicsnemo-sym (no-build-isolation)..."
"$PIP" install nvidia-physicsnemo-sym --no-build-isolation --index-url "$PYPI"

echo "  [4.7] Installing torch_geometric..."
"$PIP" install torch_geometric --index-url "$PYPI"

echo "  [4.8] Installing torch_scatter from PyG wheel (torch=${TORCH_FULL})..."
"$PIP" install torch_scatter -f "$PYG_WHEEL"

echo "  [4.9] Replacing deprecated pynvml with nvidia-ml-py..."
"$PIP" uninstall pynvml --yes 2>/dev/null || true
"$PIP" install nvidia-ml-py --index-url "$PYPI"

echo "  [4.10] Installing project utilities (tfrecord, wandb, matplotlib, pandas, scipy)..."
"$PIP" install tfrecord wandb matplotlib pandas scipy --index-url "$PYPI"

echo "[4/7] Package installation complete."

# ── Step 5: Import verification ───────────────────────────────────────────────
echo ""
echo "[5/7] Verifying imports..."

"$PYTHON" - <<'PYEOF'
import sys
import importlib

checks = [
    ("torch",              lambda m: f"version={m.__version__}, cuda={m.cuda.is_available()}"),
    ("physicsnemo",        lambda m: f"version={getattr(m, '__version__', 'unknown')}"),
    ("physicsnemo.sym",    lambda m: "OK"),
    ("torch_geometric",    lambda m: f"version={m.__version__}"),
    ("torch_scatter",      lambda m: f"version={getattr(m, '__version__', 'unknown')}"),
    ("tfrecord",           lambda m: "OK"),
    ("wandb",              lambda m: f"version={m.__version__}"),
    ("matplotlib",         lambda m: f"version={m.__version__}"),
    ("pynvml",             lambda m: "OK (via nvidia-ml-py)"),
]

all_ok = True
for name, info_fn in checks:
    try:
        mod = importlib.import_module(name)
        print(f"  [OK]   {name:<25} {info_fn(mod)}")
    except Exception as e:
        print(f"  [FAIL] {name:<25} {e}", file=sys.stderr)
        all_ok = False

import torch
if not torch.cuda.is_available():
    print("  WARNING: torch.cuda.is_available() = False — GPU not visible to PyTorch.")

# Verify torch version meets minimum requirement
from packaging.version import Version
if Version(torch.__version__) < Version("2.5.0"):
    print(f"  [FAIL] torch {torch.__version__} < 2.5.0 — physicsnemo 2.0.0 requires >= 2.5", file=sys.stderr)
    all_ok = False

if not all_ok:
    sys.exit(1)
PYEOF

echo "[5/7] Import verification passed."

# ── Step 6: Export environment snapshot ───────────────────────────────────────
echo ""
echo "[6/7] Exporting environment snapshots..."

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

conda env export --prefix "$ENV_DIR" > "${SCRIPT_DIR}/environment.yml"
echo "  Written: environment.yml"

"$PIP" freeze > "${SCRIPT_DIR}/requirements.txt"
echo "  Written: requirements.txt"

echo "[6/7] Snapshots saved."

# ── Step 7: Summary ───────────────────────────────────────────────────────────
echo ""
echo "=========================================="
echo "  [7/7] Setup complete!"
echo "=========================================="
echo "  ENV_DIR    : $ENV_DIR"
echo "  Python     : $("$PYTHON" --version)"
echo "  PyTorch    : $("$PYTHON" -c 'import torch; print(torch.__version__)')"
echo "  Log        : $LOG_FILE"
echo ""
echo "  Activate with:"
echo "    conda activate $ENV_DIR"
echo ""
