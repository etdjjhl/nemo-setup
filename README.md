# NeMo Environment Setup

一键搭建 NVIDIA PhysicsNeMo conda 环境的脚本，适用于 CUDA 12.1 + RTX 3090 (WSL2) 场景。

## 快速开始

```bash
bash setup_nemo_env.sh
```

首次运行约需 10–20 分钟（主要耗时在 PyTorch 和 physicsnemo-sym 的下载与编译）。

## 选项

| 参数 | 说明 |
|------|------|
| `--env-dir <path>` | 指定 conda 环境目录（默认：`~/work/env_conda/nemo`） |
| `--conda-sh <path>` | 指定 conda.sh 路径（默认：自动检测） |
| `--force` | 删除已有环境并重新创建 |
| `--dry-run` | 只打印解析后的配置，不执行任何安装 |
| `--help` | 显示帮助信息 |

也可通过环境变量指定路径（CLI 参数优先级更高）：

```bash
NEMO_ENV_DIR=~/my_env bash setup_nemo_env.sh
NEMO_CONDA_SH=~/mambaforge/etc/profile.d/conda.sh bash setup_nemo_env.sh
```

## 使用示例

```bash
# 先确认配置再安装
bash setup_nemo_env.sh --dry-run

# 自定义环境目录
bash setup_nemo_env.sh --env-dir /data/envs/nemo

# 重建已有环境
bash setup_nemo_env.sh --force
```

## 安装内容

| 包 | 版本 | 说明 |
|----|------|------|
| Python | 3.11 | |
| torch | 2.5.1+cu121 | physicsnemo 2.0.0 要求 ≥ 2.5 |
| torchvision | 0.20.1+cu121 | 与 torch 版本绑定 |
| torchaudio | 2.5.1+cu121 | 与 torch 版本绑定 |
| numpy | <2.0 | physicsnemo-sym 兼容性限制 |
| nvidia-physicsnemo | latest | 核心库 |
| nvidia-physicsnemo-sym | latest | 需要 `--no-build-isolation` |
| torch_geometric | latest | GNN 支持 |
| torch_scatter | latest | 从 PyG wheel 安装，版本与 torch 绑定 |
| nvidia-ml-py | latest | GPU 监控（替代已弃用的 pynvml） |
| tfrecord | latest | 读取 DeepMind TFRecord 数据集 |
| wandb | latest | 训练过程追踪 |
| matplotlib / pandas / scipy | latest | 工具库 |

## conda.sh 自动检测顺序

未指定 `--conda-sh` 时，脚本按以下顺序查找：

1. `~/miniconda3/etc/profile.d/conda.sh`
2. `~/anaconda3/etc/profile.d/conda.sh`
3. `~/miniforge3/etc/profile.d/conda.sh`
4. `~/mambaforge/etc/profile.d/conda.sh`
5. `/opt/conda/etc/profile.d/conda.sh`

## 安装完成后

```bash
conda activate ~/work/env_conda/nemo
```

脚本会在当前目录生成：
- `environment.yml` — conda 环境快照
- `requirements.txt` — pip 依赖快照
- `setup_nemo_env.log` — 完整安装日志

## 环境要求

- NVIDIA 驱动 ≥ 450
- CUDA Toolkit 12.x（`nvcc` 可用）
- g++（`sudo apt-get install build-essential`）
- Conda（miniconda3 / anaconda3 / miniforge3 均可）
