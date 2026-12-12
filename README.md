<p align="center">
  <img src="docs/app-icon.png" width="104" height="104" alt="">
</p>

<h1 align="center">Simple Melody</h1>
<p align="center"><strong>在 Mac 上写下一句，跟着节拍唱一遍。</strong></p>
<p align="center">按主歌和副歌整理歌词，把读音写在字上方，把灵感留在手边。</p>

<p align="center">
  <a href="https://github.com/VlanTech/Simple-Melody/releases/download/v1.8.6/SimpleMelody-1.8.6.dmg"><img src="assets/download-dmg.svg" height="46" alt="下载 macOS 安装包 DMG"></a>
  &nbsp;
  <a href="https://github.com/VlanTech/Simple-Melody/releases/download/v1.8.6/SimpleMelody-1.8.6.zip"><img src="assets/download-zip.svg" height="46" alt="下载 ZIP"></a>
</p>
<p align="center">
  macOS 14+ · Apple Silicon 和 Intel · <a href="https://github.com/VlanTech/Simple-Melody/releases/tag/v1.8.6">1.8.6 更新说明</a> · <a href="#安装与校验">安装与校验</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/v1.8.6/editor-dark.png">
  <img src="assets/v1.8.6/editor-light.png" alt="《沿海慢车》的创作窗口。左边切换曲目，中间写主歌与副歌，右边记下车轮声和木吉他的编曲想法。">
</picture>

## 从一段副歌开始

> 再慢一点吧，沿海的慢车<br>
> 让这一站的晚霞多停一刻

下载 [《沿海慢车》示例歌词](https://raw.githubusercontent.com/VlanTech/Simple-Melody/v1.8.6/samples/沿海慢车.smelody.txt)，在左下角点「导入歌曲」，就能打开图里的两段歌词和三条创作笔记。

**先听听这句话有多长。** 展开歌曲信息，点 **4/4 · 92 BPM**。跟着旋律连点「Tap 测速」，或点数字输入速度。点圆圈可以切换强拍、弱拍和静音。收起浮窗，节拍会继续响。试到合适的速度，再点「保存到歌曲」写入速度和拍号。

![节拍器的深色界面，可以逐拍调整重音、修改速度和拍号、选择细分与音色](assets/v1.8.6/metronome.png)

**让副歌早一拍进来。** 按住 <kbd>⌘</kbd>，点主歌拍数旁的 **−**，把 16 拍改为 15 拍。松开 Command，再点 **+** 就会对齐到 16 拍，点 **−** 则回到 12 拍。点「跟段」听一遍衔接。

**保留另一种写法。** 在右栏记下备选句和编曲想法。按住 <kbd>⌘</kbd> 点击「笔记」「译文」或折叠按钮，能一次展开或收起全曲对应的内容。写日语歌词时，还可以给同一个汉字在不同位置标上不同读音。[查看日语示例](samples/桜の約束.smelody.txt)

## 把作品带走

| 你要做的事 | 使用方式 |
| --- | --- |
| 发一首歌给合作者 | 导出 `.smelody.txt`，可选择正文、译文、注音、笔记、灵感和段落拍数。导入后会创建新曲目。 |
| 换一台 Mac 或保留完整曲库 | 使用完整曲库备份。恢复会替换当前曲库，包含文件夹和回收站。详见[文本与备份格式](docs/v1.8.6/TEXT_AND_BACKUP_FORMATS.md)。 |
| 把歌词交给创作工具 | 可导出[词炼成](skills/smelody-lyric-create/SKILL.md)和[曲炼成](skills/smelody-music-create/SKILL.md)指南，里面有格式和示例。 |

曲库保存在本机。写词、打拍、导入和导出都无需配置模型。使用 Imagine 时，请求内容会发送给你配置的模型服务，API Key 存放在 macOS 钥匙串。

<details>
<summary><strong>接入 IDE 和 MCP 客户端</strong></summary>

在「设置 → MCP 接入管理」手动启用 MCP。所有接入的本机客户端共用同一套权限，无需逐个配对。启用前请先核对曲库访问范围和写入权限。客户端无法读取或修改 API Key、模型端点或 MCP 总开关。

[连接配置与权限说明](SimpleMelody/Resources/MCP_CONNECT.md) · [工具与写作流程](SimpleMelody/Resources/HarnessWorkflow.md)

</details>

## 安装与校验

两个下载包包含同一份通用应用，任选其一。打开 [DMG](https://github.com/VlanTech/Simple-Melody/releases/download/v1.8.6/SimpleMelody-1.8.6.dmg)，把 SimpleMelody 拖入「应用程序」。使用 [ZIP](https://github.com/VlanTech/Simple-Melody/releases/download/v1.8.6/SimpleMelody-1.8.6.zip) 时先解压再拖入。升级前建议先备份曲库。

> **首次打开**　本版采用本地签名，未经 Apple 公证，macOS 可能提示无法验证开发者。请先确认下载来源并核对文件校验值。

<details>
<summary><strong>1.8.6 · SHA-256 校验值</strong></summary>

在下载目录打开终端，执行 `shasum -a 256 SimpleMelody-1.8.6.dmg`。下载 ZIP 时将后缀改为 `.zip`。

```text
390e21da71e4fd72ec290b427c1c9e91886ac7bb7e9f101a82fa0162f133892f  SimpleMelody-1.8.6.dmg
bfb10f0f8f658d5e15c61a7307aec1a83a62e78e3c6eaca857896d53a0b3f8bd  SimpleMelody-1.8.6.zip
```

</details>

<details>
<summary><strong>从源码运行与测试</strong></summary>

```bash
git clone https://github.com/VlanTech/Simple-Melody.git
cd Simple-Melody
open SimpleMelody.xcodeproj
```

在 Xcode 选择 SimpleMelody 方案，按 ⌘R 运行，按 ⌘U 执行测试。自行构建的应用与正式版使用同一标识，试用前请备份曲库。

</details>

---

[反馈问题](https://github.com/VlanTech/Simple-Melody/issues) · [历次更新](https://github.com/VlanTech/Simple-Melody/releases) · [MIT 许可](LICENSE) · © 2026 VlanTech / Vlan_Channel
