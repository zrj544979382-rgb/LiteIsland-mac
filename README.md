# LiteIsland · 轻岛

在 Mac 顶部看今天还剩几件事。悬停看预览，点击展开，勾选即保存。待办、速记、历史检索和统计都能离线使用。

**v0.2.0 Preview** · Apple Silicon · macOS 26 · MIT

[下载预览版](https://github.com/zrj544979382-rgb/LiteIsland-mac/releases/tag/v0.2.0) · [反馈问题](https://github.com/zrj544979382-rgb/LiteIsland-mac/issues)

## 安装与更新

下载 DMG 和校验文件，在下载目录执行 `shasum -a 256 -c LiteIsland-0.2.0-arm64.dmg.sha256`。打开磁盘映像，把应用拖入 Applications 后启动。此预览版仅作临时签名，未获 Apple 公证。系统可能阻止打开，可选择从源码构建。请勿同时运行多个版本。

在设置的「版本更新」页可关闭每日自动查询或手动检查。应用仅查询此仓库的公开 Releases，包含预览版本，不发送任务内容。发现新版本后由你前往 GitHub 下载。更新前退出应用并备份本地数据目录。

## 常用操作

| 入口 | 用法 |
| --- | --- |
| Control + Option + 空格 | 展开或收起助手，Esc 返回 |
| 待我处理 → 搜索，或 ⌘F | 跨日期与完成状态查找任务标题和正文，空格分隔多个关键词 |
| 统计 → 按周或按年 | 查看新增、完成、延期和重开，点 AI 复盘预览本期变更 |
| 速记 | 多标签记录，选择重要内容转为事项 |
| 设置 | 完成插图、登录启动、可选飞书同步及版本检查 |

## AI 复盘

默认使用 OpenAI 兼容接口，输入服务商的 Base URL（例如 `https://api.openai.com/v1`）、模型名和自己的密钥，应用自动追加 `/chat/completions`。远端地址必须使用 HTTPS，禁止在地址中嵌入密钥。本地测试可用回环地址。密钥仅在本次进程中保存，退出后重新填写。仅在确认发送时请求服务，可能计费。

发送预览包含本期计数及最近至多 20 条变更的任务信息，包括当前标题、状态、优先级、动作和日期。标题本身可能敏感。任务正文、稳定 ID、速记和剪贴板不随复盘发送。可显式选择本机 Ollama，使用本机已安装的模型，例如 `qwen3:0.6b`，服务监听 `127.0.0.1:11434`。失败不会自动换服务。模型可能出错，请用「核对记录」复查。没有可用事件的周期不生成复盘。

## 从源码运行

准备 macOS 26 SDK、Swift 6 工具链、zsh 和 Python 3.9 或更新版本，无第三方 Swift 包。

在源码根目录执行下列命令。先退出其他版本，避免全局快捷键冲突。签名为本机临时签名，未公证。

```zsh
scripts/build.sh
scripts/test.sh
open .build/LiteIsland.app
# 可选，生成磁盘映像
scripts/dmg.sh
```

顶部中央悬停预览，点击或按 Control + Option + 空格展开，Esc 收起。点标题编辑，点优先级循环切换，点圆圈完成，已处理里可重开。统计按本地时区，周一开始，自然年汇总。次数保留重复完成，项数按 ID 去重。详情显示当前标题。多屏可停留或拖动切换，菜单可固定。

剪贴板与登录启动由用户自行开启。剪贴板可能包含私人内容，开启前请确认接受本地保存。若系统要求批准登录项，请在系统设置内完成。公开版使用系统符号，设置可导入自己的静态图片。

## 存储与恢复

默认目录为 ~/Library/Application Support/LiteIsland。首次启动会验证旧 state.json，保留原件和 legacy.backup，迁移后 workspace.sqlite 为唯一任务主库。任务、草稿、速记和事件在本机保存，图片、固定屏幕和剪贴板另存，未额外加密。daily 保留最近七个有启动或保存的日期的首份数据库快照。整机备份请另行保护完整目录。

先退出应用，复制完整数据目录并保留原件。下面把指定快照恢复到全新目录，清除同步授权和待传队列。用独立路径核验内容后再决定是否替换，禁止直接覆盖当前主库。回到旧版仅能读取迁移时的旧 JSON，期间新增数据不会自动回写。

```zsh
python3 scripts/restore.py "/path/to/daily/YYYY-MM-DD.sqlite" "/path/to/new-directory"
NOTCHTODO_DATA_DIR="/path/to/new-directory" .build/LiteIsland.app/Contents/MacOS/NotchTodo
```

本机协作通过运行中的应用和 scripts/tasks.py 的标准输入 JSON 完成。仅支持 list、add 和 edit，修改需要最新版本。禁止直接写数据库。示例命令只读待办列表。

```zsh
echo '{"action":"list"}' | python3 scripts/tasks.py
```

## 可选飞书

默认关闭，无需安装 CLI。若自行选择开启，请先安装并登录支持 api 子命令的 lark-cli，使用有读写权限的 user 身份。应用检测 Homebrew、/usr/local/bin 和 ~/.local/bin。路径存在不能证明鉴权成功。先用一张空白测试表准备独占的普通文本列，任务ID和标题必填，日期、优先级和状态可留空排除。禁止多人同时改这些列。

进入设置的飞书同步页，填写 Base ID、表 ID 及列名。默认仅含以后新建的任务。勾选包含现有会把已完成也纳入。保存配置后再次确认才启用。单向写入所选列，排除上下文、图片、速记及剪贴板。编辑约四秒后合并，失败按五分钟至一小时退避。长时间无操作无需手动保存。冲突请逐条核对任务 ID 与远端独占列，修正后重查。停用清空未发送队列，在途请求可能完成，远端历史保留。重新开启须重新选择范围。远端并发修改无法原子防护。

## 验证边界

本机验证覆盖 Apple Silicon macOS 26 上的原生点击、恢复、双屏、搜索和本地模型。不同机型、持续休眠、系统登录后启动及各服务商兼容性仍需反馈。飞书不是双向编辑工具，启用前请用专表小范围核对。请勿在公开 Issue 中上传密钥、完整数据库或个人截图。


退出其他版本，在已解锁的 Mac 上运行。界面测试会弹出原生窗口，使用独立临时目录。同步测试只用模拟数据与本机替身进程。真实远端和其他机型须另验。

```zsh
python3 Tests/bridge_test.py
python3 scripts/ui_test.py .build/test-gui
python3 scripts/ui_test.py .build/test-progress --progress-check
python3 scripts/ui_test.py .build/test-settings --utility-check
```

屏幕几何逻辑参考 NotchIsland，保留 ThirdParty/NotchIsland 内的 MIT 文本、来源和版本。该许可证仅适用对应第三方内容。其余自有代码采用 MIT 许可，见 LICENSE。
