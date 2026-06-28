# OrionVM

在 iPad / iPhone 上原生运行 ARM64 Linux 虚拟机。

基于嵌入式 QEMU v11.0.1 静态库，SwiftUI + SwiftTerm 构建。无需越狱，无需网络连接。

## 功能

- **虚拟机管理** — 创建、编辑、删除虚拟机，持久化配置
- **终端控制台** — 基于 SwiftTerm 的原生终端，支持键盘输入和 Metal 渲染
- **镜像目录** — 内置 Alpine/Ubuntu/Debian 镜像，支持远程配置拉取
- **应用模板** — 一键部署 Docker、Nginx、PostgreSQL 等应用
- **内存监控** — 全局内存占用条，实时显示系统/虚拟机/空闲内存
- **iPad 适配** — 横屏分栏（左列表右终端），竖屏导航

## 架构

```
OrionVM (SwiftUI)
├── Tab 1: 虚拟机管理
│   ├── VMListView        — 虚拟机列表 + iPad 分栏
│   ├── VMDetailView      — 虚拟机配置编辑
│   ├── VMListViewModel   — 虚拟机生命周期管理
│   └── TerminalConsoleView — SwiftTerm 终端控制台
├── Tab 2: 镜像管理
│   ├── ImagesView            — 镜像浏览 / 下载
│   └── ImageDownloadManager  — 远程配置拉取 + 下载管理
├── Tab 3: 应用模板
│   └── TemplatesView     — 一键部署模板卡片
├── Backend
│   ├── QEMUBackend       — QEMU 进程 / 嵌入式库调度
│   ├── QEMUWrapper       — C/ObjC 桥接层
│   └── HypervisorBackend — 后端协议抽象
└── Persistence
    ├── PersistenceManager — JSON 持久化
    └── DiskManager        — qcow2 磁盘创建
```

## 构建

### 前置条件

- macOS 26+ + Xcode 26+
- iOS / iPadOS 26+ 模拟器或设备

### QEMU 静态库

项目使用了预编译的 QEMU aarch64 静态库（Git LFS 管理）：

- `libs-device/` — arm64 iOS 设备
- `libs-simulator/` — arm64 模拟器

如需自行编译，参考 QEMU 交叉编译文档，目标 `aarch64-softmmu`，启用 `--enable-static`。

### 编译

```bash
open NextOS.xcodeproj
# 选择 NextOS scheme → iPad (A16) 模拟器 → Run
```

## 镜像配置

`images.json` 是远程镜像目录配置文件。在镜像页填入此文件的 URL 即可拉取远程镜像列表。

格式：

```json
{
  "version": 1,
  "images": [
    {
      "id": "alpine-3.21",
      "name": "Alpine Linux 3.21",
      "os": "Alpine",
      "version": "3.21.0",
      "arch": "aarch64",
      "url": "https://.../alpine-virt.iso",
      "sizeBytes": 55000000,
      "type": "iso",
      "description": "轻量级安全 Linux"
    }
  ]
}
```

可托管在 GitHub 仓库中，通过 `raw.githubusercontent.com` 分发。

## 限制

- iOS 平台仅支持同时运行一台虚拟机（QEMU 全局状态限制）
- iOS 版本网络已禁用（QEMU SLIRP 用户态网络未编译）
- 需重启 App 才能运行新虚拟机（同一进程仅允许一次 QEMU 初始化）

## 许可

MIT License
