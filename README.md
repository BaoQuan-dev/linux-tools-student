# Linux系统运维工具箱

操作系统课程设计项目 — 软件工程2024级

## 项目简介

一个基于Bash Shell脚本的Linux系统自动化运维工具包，采用模块化架构设计，集系统监控、安全审计、文件管理、日志分析于一体。

## 运行环境

- **操作系统**：Ubuntu 22.04 LTS Server (推荐) 或 CentOS Stream 8/9
- **Shell**：Bash 4.0+
- **依赖命令**：awk, sed, grep, ps, df, find, tar, stat, who
- **可选依赖**：dialog 或 whiptail（提供图形化菜单界面）

## 模块结构

```
linux-ops-toolkit/
├── main.sh          # 主控与调度中心 (统一入口)
├── common.sh        # 公共函数库 (颜色/日志/工具函数)
├── monitor.sh       # 模块一：系统性能监控仪
├── tracker.sh       # 模块二：用户活动追踪器
├── scanner.sh       # 模块三：文件系统扫描仪
├── analyzer.sh      # 模块四：日志分析引擎
├── toolkit.conf     # 全局配置文件
├── logs/            # 运行日志目录
├── reports/         # HTML报告输出
├── archive/         # 日志归档目录
└── README.md
```

## 快速开始

### 1. 进入工具箱目录
```bash
cd linux-ops-toolkit
```

### 2. 启动主菜单
```bash
bash main.sh
```

### 3. 模块独立运行（可选）
```bash
bash monitor.sh summary    # 查看系统性能面板
bash tracker.sh full       # 用户活动追踪报告
bash scanner.sh full       # 文件系统全面扫描
bash analyzer.sh menu      # 日志分析菜单
```

### 4. 自动化模式（用于定时任务）
```bash
bash main.sh --auto-inspect   # 静默巡检
bash main.sh --auto-report    # 生成HTML日报
bash main.sh --disk-check     # 磁盘空间检查
bash main.sh --daemon         # 守护进程模式
```

## 功能说明

### 模块一：系统性能监控仪
- CPU使用率实时采集（通过 `/proc/stat` 两次采样差值计算）
- 各核心独立使用率展示（含ASCII进度条）
- 1/5/15分钟系统平均负载
- ASCII Art 负载趋势图（基于历史数据）
- 物理内存与Swap空间分析，超阈值红色告警
- 资源消耗 Top 5 进程排行（支持CPU/内存排序）
- 支持单次查看和持续刷新两种模式

### 模块二：用户活动追踪器
- 当前登录会话实时监控
- 登录历史记录查询（解析 `/var/log/wtmp`）
- 登录失败审计与统计
- 暴力破解检测（IP维度聚合分析）
- sudo权限使用轨迹追踪
- `/etc/sudoers` 配置审查

### 模块三：文件系统扫描仪
- 磁盘分区使用率检查，超阈值标记
- 目录空间占用估算
- 大文件查找（支持自定义大小阈值）
- 旧文件查找（按修改时间筛选）
- 交互式文件清理确认
- World Writable 安全风险扫描
- SUID/SGID 异常文件检查

### 模块四：日志分析引擎
- `tail -f` 实时日志流追踪与过滤
- 按 ERROR/WARN/INFO/DEBUG 分类统计
- 日志字段提取（时间戳、进程名分布）
- 日志轮转与 `.tar.gz` 压缩归档
- 信号捕获优雅退出（`trap`）

### 模块五：主控与调度中心
- dialog/whiptail 图形菜单（自动降级为纯文本菜单）
- 模块统一调度与参数传递
- 一键综合巡检（串联所有模块）
- 系统健康评分（0-100分，多维度加权）
- HTML日报/周报自动生成
- crontab 定时任务配置
- 守护进程模式（后台持续监控）

## 配置说明

编辑 `toolkit.conf` 可调整以下参数：

| 参数 | 默认值 | 说明 |
|------|--------|------|
| CPU_ALERT_THRESHOLD | 80 | CPU告警阈值(%) |
| MEM_ALERT_THRESHOLD | 80 | 内存告警阈值(%) |
| DISK_ALERT_THRESHOLD | 90 | 磁盘告警阈值(%) |
| LARGE_FILE_SIZE | 100M | 大文件定义阈值 |
| OLD_FILE_DAYS | 30 | 旧文件天数阈值 |
| LOG_RETENTION_DAYS | 30 | 日志保留天数 |
| BRUTE_FORCE_THRESHOLD | 5 | 暴力破解检测阈值 |

## 常见问题

**Q: 为什么某些功能提示权限不足？**
A: 部分功能（如读取 `/var/log/auth.log`、扫描系统目录）需要root权限。可使用 `sudo bash main.sh` 运行。

**Q: dialog界面显示乱码？**
A: 确保终端支持UTF-8编码。工具箱会自动检测dialog可用性，不支持时降级为纯文本菜单。

**Q: macOS/WSL能用吗？**
A: 工具箱针对Linux设计。macOS部分路径不同（无 `/proc/meminfo`），WSL基本可用但部分功能受限。

## 开发说明

- 代码风格：Shell脚本，中文注释
- 版本控制：Git（建议Gitee/GitHub私有仓库）
- 代码检查：推荐使用 ShellCheck
