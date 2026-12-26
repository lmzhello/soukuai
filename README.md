# CloudPDF Pilot（云端 PDF 助手）

一款纯本地运行的 Flutter Android 应用，通过 **WebDAV / OpenList (AList)** 统一接入你的百度网盘、阿里云盘、夸克网盘、Google Drive、OneDrive、坚果云及 NAS，在不保留本地副本的前提下直接对云端 PDF 执行 **压缩、拆分、合并**，并支持 **批量处理与定时自动化规则**。

## 核心特性

- **多网盘统一接入**：支持 OpenList / AList、坚果云、Nextcloud 及任意标准 WebDAV 服务，凭据采用 Android 安全加密存储。
- **原生本地 PDF 引擎**：内联 Android 插件 [`local_pdf_engine`](packages/local_pdf_engine)，基于 `pdfbox-android` + `PdfRenderer`：
  - **压缩**：支持「轻度（保留矢量文字）」「均衡（130 DPI）」「极致（96 DPI）」三档，若压缩后未变小自动保留原文件。
  - **拆分**：支持按页码范围拆分为多个文件、按页码范围提取为单个文件、按固定页数均分、每页拆分为独立 PDF。
  - **合并**：支持多选 PDF 并长按拖拽排序，无损合并后直接回传网盘。
- **零残留临时缓存**：每个任务使用独立临时目录，流式拉取 → 本地处理 → 回传网盘后在 `finally` 中立即彻底删除临时文件。
- **后台定时自动化**：基于 Android `WorkManager`，可配置按周期（15 分钟 ~ 每周）、仅 Wi-Fi、仅充电时自动扫描指定网盘目录并批量处理新上传的 PDF（自动去重避免重复处理）。

## 构建与运行

```bash
flutter pub get
flutter test
flutter build apk --release
```
