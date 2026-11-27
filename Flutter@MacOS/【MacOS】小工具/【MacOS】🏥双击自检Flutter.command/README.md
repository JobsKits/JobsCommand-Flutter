# `【MacOS】🏥双击自检Flutter.command`

![Jobs出品，必属精品](https://picsum.photos/1500/400)

[toc]

---

## 🔥 <span id="前言">前言</span>

输出 [**Flutter**](https://flutter.dev/) 开发环境与项目分析结果。入口：[同名脚本](<./【MacOS】🏥双击自检Flutter.command>)。

## 一、功能覆盖 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- 展示系统、[**Flutter**](https://flutter.dev/)/[**FVM**](https://fvm.app)、[**Dart**](https://dart.dev)、[**Xcode**](https://developer.apple.com/xcode)、Java、[**Android**](https://developer.android.com) SDK 和 PATH。
- 列设备。
- 执行 doctor -v 与 analyze。

## 二、输入、选项与产物 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 项目 | 当前行为 |
| --- | --- |
| 输入与默认值 | 以脚本业务目录为检查位置；识别旧 .fvm/fvm_config.json |
| 输出与作用位置 | 终端诊断输出和运行日志 |
| 依赖 | 对应平台的 [**Flutter**](https://flutter.dev/)、[**Dart**](https://dart.dev)、[**Xcode**](https://developer.apple.com/xcode)、Java 与 [**Android**](https://developer.android.com) SDK |

## 三、运行方式 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

在本 README 所在目录打开终端，也可双击同名 `.command`。先阅读内置自述，确认显示的目标再继续；`Ctrl+C` 可取消。

```shell
zsh './【MacOS】🏥双击自检Flutter.command'
```

## 四、风险与能力边界 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

主要检查现状，不自动完成所有依赖修复；analyze 要求有效工程，工具缺失或非工程目录会影响报告。

## 五、日志与核对 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

运行状态输出到终端；日志由脚本的 `LOG_FILE` 指定，通常位于系统临时目录、以脚本名去扩展名后加 `.log` 命名。部分业务阶段会重新设置日志，请以实际回显为准。

完成后核对：终端诊断输出和运行日志。核对实际目标、终端输出和退出状态；发现错误时保留日志，先确认停止阶段与现存产物再重试。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

### Flutter SDK网络获取

SDK首次自举和预缓存使用随包Scripts检测实际来源与连接路线，获取失败自动重测重试，Ctrl+C/终止信号取消；已有健康SDK复用。原工程pub/run/analyze等业务仅执行一次，失败不会换全局SDK再执行第二次。源与代理只作用于当前任务子进程，显式设置含空值保持；移动此包时保留完整Scripts目录。
