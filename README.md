# LiteProxy

轻量级、原生极简的 macOS 手机局域网 HTTP / HTTPS / SSE 抓包工作台。

## 核心特性

- **手机局域网抓包**：默认监听 `0.0.0.0:8867`，不修改 Mac 系统代理，可与本机 Charles（默认 `8866`）隔离共存。
- **HTTPS 动态证书解密**：本地自动生成 10 年期 Root CA（存于 `~/Library/Application Support/LiteProxy/`），按域名动态签发叶证书完成 MITM 解密，并提供手机端扫码下载引导页。
- **SSE 流式实时解析**：自动识别 `text/event-stream` 响应，展示首帧耗时（TTFT）、逐帧原始载荷及完整流式聚合文本。
- **极简双语工作台**：纯白底细分割线与低饱和柔和配色，支持 `中文 / EN` 一键切换、左栏自定义显示列与收起/展开、统一滑块筛选面板（类型筛选、多选域名聚焦、CONNECT 隧道隐藏与降噪规则）。
- **高效报文检视**：JSON 树默认折叠数组并支持整行点击展开/折叠、双击 Key 自动复制字段名；Headers / Params 支持双击 Key 或 Value 自动复制。

## 运行环境

- macOS 14.0+
- Swift 5.10+（仅安装 Xcode Command Line Tools 即可直接构建，无需完整 `Xcode.app`）

## 构建与本地安装

```bash
# Release 编译、生成应用图标并自动覆盖安装至 /Applications/LiteProxy.app
./scripts/build_app.sh

# 仅打包到 dist/LiteProxy.app，不自动安装到 /Applications
INSTALL=0 ./scripts/build_app.sh
```

Debug 构建与无头自测：

```bash
swift build
.build/debug/LiteProxy --headless-test 18907 --run-demo
```

## 手机端配置指南

1. 确保手机与 Mac 处于同一局域网 Wi-Fi。
2. 点击右上角 **代理配置（Proxy & Cert）** 查看本机局域网 IP 与端口（默认 `8867`）。
3. 在手机 Wi-Fi 设置中开启手动 HTTP 代理，填入上述 IP 与端口。
4. 在手机浏览器访问引导地址（或直接扫码）下载安装 `LiteProxy_Root_CA.cer`，并在手机系统设置中开启对根证书的完全信任（iOS 需在“证书信任设置”中开启；Android 需在安全设置中安装为 CA 证书）。
