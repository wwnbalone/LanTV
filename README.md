# LanTV — 跨平台局域网 IPTV 播放器（首发北京联通）

基于 **Flutter + `media_kit` (`libmpv` / FFmpeg) + SQLite 流式 EPG** 构建的轻量级、低内存局域网 IPTV 客户端，首批覆盖 **Windows** 与 **Android（手机 / 平板 / Android TV 遥控器）**，内置 **北京联通（Beijing Unicom）** 一等公民区域适配层，并支持可扩展的多地区架构。

## 核心特性

- **高性能与低内存设计**
  - **流式 XMLTV 解析**：使用 `package:xml/xml_events.dart` SAX 流式解析（自动识别 gzip 魔数），按 500 条分批写入 SQLite（WAL 模式 + 4 MB 页缓存上限），避免几十 MB 的 `epg.xml` 撑爆内存。
  - **libmpv 精细化缓冲与硬解**：直播默认低内存极速配置（`8MiB / 3s`），回看自动放宽（`32MiB / 20s`）；默认启用 `hwdec=auto-safe` 硬解与 `deinterlace=auto` 反交错，优化国内 `1080i` 直播源体验。
  - **台标缓存限额 + 虚拟滚动**：限制 `imageCache`（30 MB / 150 张）与解码尺寸（`96x64`），频道列表使用 `ListView.builder` 固定高度虚拟化渲染。
- **北京联通深度适配与可扩展区域架构**
  - 抽象 `RegionAdapter` + `RegionRegistry`，首发内置 `BeijingUnicomAdapter` 与 `GenericIptvAdapter`。
  - 支持 `rtp2httpd`（推荐，含 FCC 参数保留、`/rtp/`、`/rtsp/`、`/http/`、`r2h-token`、`TZ/UTC+8` User-Agent）、`udpxy`、`msd_lite` 与直连模式。
  - 自动将社区列表中常见的 `iptv.local` / `udpxy.local` 占位域名重写为你的局域网转发网关。
  - **回看 / 时移全链路支持**：
    - 解析 `${(b)yyyyMMddHHmmss}`、`${(e)...}`、`${(b)...|UTC}`、`{utc:YmdHMS}`、`{utcend:YmdHMS}`、`{start}`/`{end}`/`{duration}` 等模板，兼容 `catchup="default"` / `catchup="append"` 与裸 URL 自动补 `playseek=`。
    - 支持 `UTC+8` / `UTC` 时区切换与 `-8h / 0h / +8h` 回看偏移校准。
    - 支持 `followM3u` / `rtp2httpdRtsp` / `rtp2httpdTs2hls` / `directTs2hls` 策略切换。
    - 对非原生可 seek 的 RTSP-over-HTTP MPEG-TS 回看流，拖动进度条会自动重算 `playseek` 起始时间并重新拉流；对 `.m3u8` HLS 流使用原生 `seek`。
  - **CCTV / BRTV 节目单归一化匹配**：三级匹配（`tvg-id` → `tvg-name / display-name` → 区域归一化名称，如 `中央一台` → `CCTV1`、`BRTV北京卫视` → `北京卫视`、`CCTV5PLUS` → `CCTV5+`）。
- **多端自适应交互**
  - **Windows / 平板 / Android TV**：全屏视频主舞台 + 浮层毛玻璃频道抽屉与 7 天节目单回看抽屉 + 自动隐藏 OSD + 数字键换台 HUD。
  - **Android 手机**：顶部 16:9 播放器 + 底部 `频道 / 节目单 / 管理` 三栏标签。
  - 内置离线 **「北京联通演示源」**，无需连接内网转发服务器即可体验频道切换、多线、EPG 时间轴与回看 URL 生成。

- **IPTV Manager 原生深度适配（v2 局域网版 / v1 聚合版）**
  - 一键探测 `/health` 自动识别 `iptv-manager` v2（`lan-only`）与 v1（`aggregator`），直连 `/live/<id>.ts` 且绝不附带非法参数或 `r2h-token`。
  - 优先拉取结构化 `/catalog.json` 并无缝回退 `/playlist.m3u` 与 3 列 `/playlist.txt`（`分组,频道名,url`）；EPG 失败自动非致命降级。
  - 默认**合并同台多画质**（如 `BRTV北京卫视` 的 `4K HDR / 4K SDR / 1080P / 1080i` 归并为同一条目，按 `Q` 秒切画质），可在系统设置中切换回平铺独立频道模式。
- **暗夜影院（Obsidian Broadcast Cinema）纯直播重构**
  - 大屏（Windows / 平板 / Android TV）：影院播放态 + 精简 4 项 Navigation Rail 大厅（`正在播放`、`频道墙`、`订阅与网关`、`系统设置`）。
  - **极速直播优化**：libmpv 配置缓存减少换台 IPC、低延迟 MPEG-TS 探测、真实解码指标胶囊（分辨率 / FPS / 编码 / 码率）、多画质/线路异常**自动容灾切换备用画质**、350ms 延迟防闪烁缓冲胶囊。
  - 双栏 TV 频道抽屉（含 `收藏` / `最近` 分组 + 当前频道内联多画质切换）、独立画质切换浮层（`Q`）、两级 OSD（极简换台条 + 完整控台）、桌面鼠标滚轮调音量与右侧音量 HUD。
  - 手机端：精简 3 栏底部导航（`直播` / `频道` / `更多`），空状态全屏欢迎页，响应式 OSD 零溢出。
- **快捷键与遥控器操作**

| 操作 | Windows 键盘 | Android TV 遥控器 |
| :--- | :--- | :--- |
| 上一台 / 下一台 | `↑` / `↓` | 方向键 `上` / `下`、`CH+` / `CH-` |
| 返回上一个观看频道 | `Backspace` 或 `P` | — |
| 打开 / 关闭双栏频道抽屉 | `L` 或 `←` | 方向键 `左` / `OK` |
| 切换画质 / 线路 | `Q`（或无 EPG 时按 `→`/`E`） | 点击顶栏画质徽章 |
| 一键收藏当前频道 | `F` | 点击顶栏星标 |
| 调节音量 | `+` / `-` / 鼠标滚轮 | — |
| 静音开关 | `M` | — |
| 切换影院大厅 / 正在播放 | `H` | 返回键（收起浮层后） |
| 直接按台号换台 | 数字键 `0–9` | 数字键 `0–9` |
| 播放 / 暂停 | `Space` | 播放/暂停键 |
| 切换全屏 | `Enter` 或 `F11` 或双击画面 | — |
| 诊断信息浮层 (HUD) | `I` | — |
| 关闭浮层 / 退出全屏 / 返回大厅 | `Esc` | 返回键 |

## 快速开始（北京联通 + `rtp2httpd`）

1. 在 OpenWrt / 旁路由 / NAS 上部署 [stackia/rtp2httpd](https://github.com/stackia/rtp2httpd)。
2. 打开 LanTV，点击 **「配置北京联通 / 局域网订阅」**。
3. 选择预设模板：
   - **局域网 rtp2httpd 直连列表（推荐）**：填写 `http://<你的网关IP>:5140/playlist.m3u` 与 `http://<你的网关IP>:5140/epg.xml.gz`。
   - **北京联通公开列表 (`iptv.local` 自动重写)**：配合 `zzzz0317/beijing-unicom-iptv-playlist` 的 `iptv-unicast.m3u`，客户端会自动将 `iptv.local` 替换为你的网关地址。
   - **北京联通组播原始列表**：自动把 `rtp://` 组播与 `rtsp://` 回看重写为 `rtp2httpd` 的 `/rtp/`、`/rtsp/` HTTP 代理流。
4. 点击 **「测试」** 验证局域网网关连通性，再点击 **「保存并同步」**。
5. 若回看时间相差 8 小时，在订阅编辑弹窗中切换 **回看时间时区**（`UTC+8` / `UTC`）、调整 **回看偏移**（`-8h / 0h / +8h`）或开启 **注入 `TZ/UTC+8` User-Agent**。

> 如需体验界面与回看逻辑，可直接在欢迎页点击 **「载入北京联通演示源」**。

## 开发与构建

```bash
# 安装依赖
flutter pub get

# 静态检查与自动化测试
flutter analyze
flutter test

# 构建 Android APK（手机 + 平板 + Android TV 通用包）
flutter build apk --release

# 在 Windows 主机构建 Windows x64 客户端
flutter build windows --release
```

仓库已内置 [`.github/workflows/build.yml`](.github/workflows/build.yml)，推送至 GitHub 后会自动执行测试并打包 **Android APK** 与 **Windows x64 绿色压缩包**。
