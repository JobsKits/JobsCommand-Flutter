# `【MacOS】⬆️双击更新Flutter依赖.command`

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、功能覆盖](#jobs-toc-heading-2)
- [二、输入、选项与产物](#jobs-toc-heading-3)
- [三、运行方式](#jobs-toc-heading-4)
- [四、风险与能力边界](#jobs-toc-heading-5)
- [五、日志与核对](#jobs-toc-heading-6)
  - [Flutter SDK获取前置](#jobs-toc-heading-7)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

选择清空缓存重拉或逐依赖更新 [**Flutter**](https://flutter.dev/) 包。入口：[同名脚本](<./【MacOS】⬆️双击更新Flutter依赖.command>)。

## <span id="jobs-toc-heading-2" data-jobs-toc="v2">一、功能覆盖 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

- 识别工程与 [**FVM**](https://fvm.app)。
- 通过 [**fzf**](https://formulae.brew.sh/formula/fzf) 选择清空 hosted/pub.dev 缓存并 pub get，或逐项查询过期依赖、修改约束后 pub get。
- 展示最后的 outdated 结果。

## <span id="jobs-toc-heading-3" data-jobs-toc="v2">二、输入、选项与产物 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

| 项目 | 当前行为 |
| --- | --- |
| 输入与默认值 | 拖入含 pubspec.yaml 与 lib/ 的目录；清空分支要求按业务提示确认；依赖列表由当前工程产生 |
| 输出与作用位置 | 工程 pubspec.yaml、pubspec.lock 与 Pub 缓存 |
| 依赖 | [**Flutter**](https://flutter.dev/) 或 [**FVM**](https://fvm.app)、[**fzf**](https://formulae.brew.sh/formula/fzf)、[**Homebrew**](https://brew.sh/) 与网络 |

## <span id="jobs-toc-heading-4" data-jobs-toc="v2">三、运行方式 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

在本 README 所在目录打开终端，也可双击同名 `.command`。先阅读内置自述，确认显示的目标再继续；`Ctrl+C` 可取消。

```shell
zsh './【MacOS】⬆️双击更新Flutter依赖.command'
```

## <span id="jobs-toc-heading-5" data-jobs-toc="v2">四、风险与能力边界 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

全局 Pub 缓存分支影响其它项目；逐依赖分支会改约束和锁文件。建议先备份工程配置，失败后对照差异，不把此入口理解成只读检查。

## <span id="jobs-toc-heading-6" data-jobs-toc="v2">五、日志与核对 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

运行状态输出到终端；日志由脚本的 `LOG_FILE` 指定，通常位于系统临时目录、以脚本名去扩展名后加 `.log` 命名。部分业务阶段会重新设置日志，请以实际回显为准。

完成后核对：工程 pubspec.yaml、pubspec.lock 与 Pub 缓存。核对实际目标、终端输出和退出状态；发现错误时保留日志，先确认停止阶段与现存产物再重试。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。

Homebrew 下载按当前公网出口选源。仅中国大陆出口优先测试清华和中科大镜像。境外和地区未知时只测官方线路，低速或失败重试也不访问大陆镜像。跳过更新且无需下载时不探测。保留用户显式源，不改全局配置。 交互终端的退出码零绿、非零红，日志为纯文本。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>


### <span id="jobs-toc-heading-7" data-jobs-toc="v2">Flutter SDK获取前置</span><!-- jobs-toc:heading-end -->

所有实际Flutter调用通过随包SDK适配器：首次Dart/engine补齐先检测来源和网络，失败持续退避重试至成功或用户中断；首个FVM调用也先校验其已确认的外部Dart运行时。明确的平台在build/run前单独预缓存，真实设备平台来自设备JSON；不改全局源、代理、Shell或Git配置。SDK获取重试只作用于前置阶段；原工程业务参数、诊断与恢复流程保持原设计，不由选路额外重放。请随入口保留完整Scripts目录。
