<p align="center"><img src="Web/mark.png" width="108" alt="声笺配音图标"></p>

# 声笺配音 · doubaopeiyin

用豆包语音合成 2.0 把文稿转成旁白、播客或有声故事。在 macOS 窗口里调好音色和语气，保存成预设，之后用一条 `peiyin` 命令复用。桌面端和命令行共用同一组设置和钥匙串凭据。

**[下载 macOS 通用安装包（DMG）](https://github.com/KevinWu1431/doubaopeiyin/releases/download/v1.0.2/doubaopeiyin-1.0.2-macOS-universal.dmg)**  ·  [所有版本与校验文件](https://github.com/KevinWu1431/doubaopeiyin/releases)

![声笺配音编辑器，左侧输入文稿，右侧选择声音和导出格式](docs/studio.png)

- 从 32 个内置音色中挑选，也可以直接套用深夜电台、知性旁白、短视频解说、睡前故事四个预设。
- 用一句话描述语气，单独调节语速和音量。支持导入 UTF-8 文本、波形试听和本机历史记录。
- 输出 MP3 或 24 kHz 单声道 WAV。可用豆包返回的时间戳生成 SRT 字幕。
- 支持标准输入、JSON 输出和离线请求预览，便于在 Codex 或脚本里调用。

## 下载安装

支持 macOS 14 及以上的 Apple 芯片和 Intel Mac。打开 DMG，将「声笺配音」拖到「Applications」，弹出磁盘映像，从「应用程序」启动。无需安装 Xcode。每台 Mac 需单独配置自己的密钥。

安装包仅作本地签名，未经过 Apple 公证。若系统提示无法验证开发者，请先核对下载来源和 SHA-256，也可以选择从源码构建。将 DMG 和同名的 `.sha256` 文件下载到同一目录，再在该目录执行以下命令。

```sh
shasum -a 256 -c doubaopeiyin-1.0.2-macOS-universal.dmg.sha256
```

若要在终端或 Codex 使用 CLI，可在安装后执行以下命令。确保 `~/.local/bin` 在 PATH 中。通过 DMG 安装时，后文示例中的 `./peiyin` 对应 `peiyin`。

```sh
mkdir -p "$HOME/.local/bin"
ln -s "/Applications/声笺配音.app/Contents/Resources/peiyin" "$HOME/.local/bin/peiyin"
peiyin --help
```

## 从源码运行

需要 macOS 14 或更新版本，以及带 Swift 编译器的 Xcode 或 Command Line Tools。应用使用 Swift、AppKit、WebKit 和 AVFoundation，构建时无需下载第三方软件包。

```sh
git clone https://github.com/KevinWu1431/doubaopeiyin.git
cd doubaopeiyin
chmod +x build.command package.command peiyin Tests/run.command
./build.command
./peiyin open
```

脚本在项目目录生成适合本机架构的 `声笺配音.app`，并进行本地签名。也可以双击应用打开。需要自己生成通用 DMG 时，在项目根目录运行 `./package.command`，文件将写入 `dist/`。命令行启动器 `peiyin` 与应用需要放在同一目录。

如需从其他目录直接调用，可以在项目根目录执行以下两条命令。确保 `~/.local/bin` 已加入 PATH。若已有同名命令，第二条会提示文件已存在。

```sh
mkdir -p "$HOME/.local/bin"
ln -s "$PWD/peiyin" "$HOME/.local/bin/peiyin"
```

## 第一次配音

1. 在[火山方舟 Agent Plan 个人版控制台](https://console.volcengine.com/ark/region:cn-beijing/subscription/agent-plan)获取专属 API Key。在应用右上角的「API 设置」里填写。
2. 想让命令行共享密钥时，勾选「保存到此 Mac 的钥匙串」。不勾选时，密钥只在本次桌面会话中有效。CLI 也可以从环境变量 `PEIYIN_API_KEY` 取值，优先于钥匙串。
3. 输入文稿，点「切换音色」，在「语气」输入框直接描述想要的声音，留空使用默认语气。例如“像在给朋友读一封很久以前的信，放轻声音，句尾稍作停顿”。按 ⌘↵ 生成配音，试听后导出。
4. 打开「声音预设」，给当前设置起个名字，点「保存当前设置」。自定义预设只含音色、语气、语速和音量。

**实际合成会把文稿和语音指令发送给豆包并消耗套餐额度。** 若开启超额后付费，用尽额度后可能产生额外费用。具体音色权限和效果取决于服务端。建议先用短句试听。

## 用命令行配音

以下命令只做本地检查。请求预览会打印文稿，分享日志前请去掉私密内容。

```sh
./peiyin --help
./peiyin status --json
./peiyin voices
./peiyin presets
./peiyin "晚安，好梦。" --preset 深夜电台 -o 晚安.mp3 --dry-run
```

下面的示例会调用语音服务。

```sh
./peiyin "晚安，好梦。" --preset 深夜电台 -o 晚安.mp3
./peiyin -f 文稿.txt --voice 云舟 --speed 0.95 --volume 100 \
  --style "低沉温暖，最后一句放轻" --srt -o 旁白.wav --json
echo "今天我们去海边。" | ./peiyin - --preset 知性旁白 -o 旅行.mp3
```

| 参数 | 用法 |
| --- | --- |
| `-t`、`-f`、`-` | 直接传文字、从文件读取或从标准输入读取。一次选一种，也可以直接写文稿作为位置参数。 |
| `--preset` | 使用桌面端保存的预设或内置预设。单独传入的声音参数优先。 |
| `--voice`、`--style` | 音色名称或 ID，语气名称或自定义语音指令。 |
| `--speed`、`--volume` | 语速 0.5 至 2 倍，音量 50 至 200 的整数。 |
| `-o`、`--srt` | 扩展名决定音频格式。可选同名字幕文件，需服务端返回有效时间戳。 |
| `--json`、`--dry-run` | 输出机器可读的结果，或只检查本地请求参数。 |

单次文稿上限为 3,000 字。服务端可能有额外长度限制。CLI 不覆盖已有文件，输出目录须存在。若返回 `warning`，请检查输出路径或字幕状态。中断和超时不会自动重试。

## 数据和测试

桌面端将文稿和配音历史存放在 `~/Library/Application Support/Shengjian/Takes/`，自定义预设保存在同级的 `presets.json`。CLI 直接输出到指定位置。请勿把真实密钥、私密文稿或包含个人信息的日志提交到仓库。

在已登录的 Mac 图形桌面运行 `./Tests/run.command` 即可执行离线测试。测试使用合成的测试音和模拟分片响应，覆盖请求参数、错误处理、字幕时间戳、音频解码、界面和预设共享，不消耗套餐额度。通过离线测试不能证明账号或音色已获授权。

## 许可证与资料

本项目是独立开发的客户端，采用 [MIT 许可证](LICENSE)。界面使用的 Lucide 和 Feather 图标保留[原始许可声明](Web/Lucide-LICENSE.txt)。应用图标由 AI 辅助生成。第三方商标、模型、音色和云服务的使用遵循各自权利人及服务商的条款。

[Agent Plan 语音模型](https://ark.volcengine.com/region:cn-beijing/docs/agent-plan-personal-voice-model) · [HTTP 合成接口](https://docs.volcengine.com/docs/6561/1598757?lang=zh) · [音色目录](https://www.volcengine.com/docs/doubao-voice/tone-list-3)
