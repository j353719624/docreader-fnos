# DocReader for fnOS（飞牛）

WeKnora 标准版的文档解析服务（gRPC）原生 fnOS 应用（FPK）：把官方 `wechatopenai/weknora-docreader` 容器搬出 Docker，以 Python 3.12 原生运行。自包含 Python 虚拟环境与全部依赖（按上游 uv.lock 锁定版本），安装零联网下载，仅监听 127.0.0.1。

## 特性

- docreader 0.9.1（与官方容器同版代码）：PDF/DOC/XLS/PPT/HTML/图片等格式的文本抽取与图片导出
- 解析引擎：builtin / markitdown / opendataloader（与容器一致）
- **依赖商店应用 Python 3.12**（manifest `install_dep_apps` 声明，应用中心自动处理安装顺序）
- 虚拟环境按 uv.lock 锁定版本构建，与容器内 3.10 栈的解析行为经全量测试对照一致（555 项通过，仅 2 个环境性差异）
- 无状态服务：按请求解析，无持久数据；卸载前停止进程并确认退出

## 客户端对接

WeKnora 的 env 保持默认即可：`DOCREADER_ADDR=127.0.0.1:50051`。

## 构建

1. `docker cp` 官方镜像的 `/app`（docreader 代码 + uv.lock）
2. 用 Python 3.12 执行 `uv sync --frozen` 构建虚拟环境
3. 组装 `app/`（代码 + venv）→ `fnpack build`

## 数据位置

- 日志：`/vol2/@appdata/docreader/logs`
- 备份共享：`docreader/backup`

## 版本

- 0.9.1-1：docreader 0.9.1（容器 same-commit 71c32af），Python 3.12.4 + 锁定依赖

上游：https://github.com/Tencent/WeKnora ，遵循其开源授权
