// 使用指南（与更新日志同格式，按 LocalizationManager 语言适配）
//
// 数据源 UsageGuideContent.sections(for:) 按当前界面语言返回不同 markdown 内容

import SwiftUI

// MARK: - 独立 Window

struct UsageGuideWindow: View {
    var body: some View {
        let frame = AppFontMetrics.usageGuideFrame
        UsageGuideView()
            .frame(
                minWidth: frame.minWidth, idealWidth: frame.idealWidth, maxWidth: frame.maxWidth,
                minHeight: frame.minHeight, idealHeight: frame.idealHeight, maxHeight: frame.maxHeight
            )
    }
}

// MARK: - 视图本体

struct UsageGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var loc = LocalizationManager.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(UsageGuideContent.sections(for: loc.language)) { section in
                        guideSectionView(section)
                        if section.id != UsageGuideContent.sections(for: loc.language).last?.id {
                            Divider()
                                .padding(.horizontal, 20)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(NSColor.textBackgroundColor))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "book.pages")
                .appFont(18, weight: .medium)
                .foregroundStyle(.tint)
            Text(L("使用指南"))
                .appFont(16, weight: .semibold)
            Spacer()
            Button {
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .imageScale(.small)
                    Text(L("关闭"))
                        .appFont(12, weight: .medium)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.1))
                )
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help(L("关闭（⌘W）"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private func guideSectionView(_ section: UsageGuideContent.Section) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: section.icon)
                    .appFont(14, weight: .semibold)
                    .foregroundStyle(.tint)
                Text(section.title)
                    .appFont(17, weight: .bold, design: .rounded)
                    .foregroundStyle(.tint)
                Spacer()
            }
            Text(.init(section.bodyMarkdown))
                .appFont(13)
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
    }
}

// MARK: - 多语言内容数据源

enum UsageGuideContent {
    struct Section: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let bodyMarkdown: String
    }

    static func sections(for lang: AppLanguage) -> [Section] {
        switch lang {
        case .simplifiedChinese:
            return zhSections
        case .traditionalChinese:
            return zhtSections
        case .english:
            return enSections
        case .japanese:
            return jaSections
        case .korean:
            return koSections
        case .spanish:
            return esSections
        }
    }

    // MARK: 简体中文

    private static let zhSections: [Section] = [
        Section(icon: "wand.and.stars", title: "快速上手", bodyMarkdown: """
Simple Melody 是一款 macOS 原生歌词创作工具。打开后主窗口会铺满当前屏幕（菜单栏和程序坞仍在），之后可以自己改大小。

**基本流程**：
1. 点工具栏 `+ 新建歌曲`，或在左侧右键新建
2. 中间区添加段落（Verse / Chorus / Bridge / ...）
3. 在段落正文里写歌词，可加读音，也可打开译文
4. 右侧「灵感与设定」记录创作背景
5. 完成后点工具栏「导出」输出 `.smelody.txt`

**快捷键**：
- `⌘N` 新建歌曲
- `⇧⌘N` 新建段落
- `⌘D` 把选中歌曲移到回收站
- `⌘W` 关闭当前窗口
- 按住 `Command (⌘)` 点击段落的 − 或 +，每次减或加 1 拍
- `Command-Esc`（`⌘Esc`）取消正在进行的 Imagine
- `Esc` 或 `⌘Esc` 取消正在进行的 Harness（MCP）写入轮
- `Command+Z`（`⌘Z`）撤回手改；没有更新的手改时，可唤起最近一轮 Harness 修改的本机回滚确认（也可点「编辑 → 回滚 Harness 工作轮」）
"""),
        Section(icon: "rectangle.stack.fill", title: "三栏布局", bodyMarkdown: """
**左侧栏（曲目库）**：
- 所有歌曲 / 文件夹 / 回收站
- 单击切换歌曲，右键弹出操作菜单
- 多选（⌘点击或⇧点击）后右键弹出批量菜单
- 拖动歌曲行可重排顺序

**中间栏（编辑区）**：
- 歌曲元信息（标题 / 艺术家 / 语言 / BPM / 调式 / 节拍）
- 段落列表：每个段落可设置类型（Verse / Chorus / ...）
- 段落正文直接写歌词；有注音时假名显示在汉字上方
- 导出按钮左边是整首歌的 Imagine

**右侧栏（灵感 / 歌词预览 / 设置）**：
- 三个入口互斥：灵感与设定、歌词预览、设置
- 灵感与设定：记录创作动机、故事背景、参考资料
- 歌词预览：像音乐 App 一样看完整歌词
- 打开设置时右边栏变宽，关掉后恢复
"""),
        Section(icon: "folder.fill", title: "文件夹管理", bodyMarkdown: """
**新建文件夹**：左侧右键 → 「新建文件夹」

**操作**：
- 把歌曲拖到文件夹标题行（双击文件夹展开后再拖）
- 右键歌曲 → 「上移 / 下移」（列表内排序，不跨文件夹）
- 右键文件夹内歌曲 → 「移到其他文件夹」（单选）/「批量移到其他文件夹」（多选）
- 右键文件夹 → 「上移 / 下移」（文件夹间排序，未归档歌曲始终在文件夹上方）
- 右键文件夹 → 「归并到文件夹」批量移动
- 右键文件夹 → 「解散文件夹」（歌曲回到根目录）
- 右键文件夹 → 「删除文件夹」（歌曲移到回收站）
- 右键文件夹 → 「导出文件夹」（导出整个文件夹为 `.txt`）

**系统回收站**：
- 固定在侧栏底部（红色 trash 图标）
- 移到回收站的歌曲可在回收站里**恢复**或**永久删除**
- 二次确认后才真正永久删除（不可恢复）

**多选**：⌘点击或⇧点击多选歌曲，右键弹出批量菜单（备份 / 导出 / 合并到新文件夹 / 合并到现有文件夹 / 移到回收站）
"""),
        Section(icon: "character.bubble.fill", title: "歌词编辑", bodyMarkdown: """
**段落类型**：Intro / Verse / Chorus / Bridge / Outro / 自定义。每种类型有独立颜色、默认 tag 和图标。

**注音**：假名显示在汉字上方，歌词本身仍是纯文本。
- 点汉字改歌词，点上方假名改注音
- 没有注音的字上方不显示假名
- 导出会保存注音的具体位置、语言和来源；重复汉字的读音也能准确往返
- 每段拍数写在 `Beats:`。导入导出都会保留；没写这一行的旧文件仍能导入

**段落拍数**　按住 `Command (⌘)`，用鼠标或触控板点段落里的 − 或 +，每次只改 1 拍。松开 Command 再点，拍数会对齐到前一个或后一个整小节。例如在 4/4 拍下，8 拍按住 ⌘ 点 − 变成 7 拍。这时松开 ⌘，点 − 到 4 拍，点 + 回到 8 拍。

**节拍器**　展开歌曲信息，点拍号或 BPM 打开节拍器。点数字键入速度，或跟着旋律连续点「Tap 测速」。点每一拍可切换强拍、弱拍和静音。试拍时可以调整拍号、细分、音色、音量和触控板反馈。再次点击入口即可收起，打拍会继续。只有点「保存到歌曲」才会写入速度和拍号。

**笔记和译文**：点段落上的「笔记」或「译文」。两者不能同时展开。按住 Command 再点笔记、译文或折叠，会对整首歌做同样的打开或收起。

**折叠 / 展开**：点击段落头右侧箭头；双击段落标题行也可切换。

**跳到某一段**：无论从编辑区点过去，还是在预览里双击，这一段都会顶到歌曲信息下面的分界线上。

**段落重排**：左键长按后拖动。拖到目标段上半插入其前、下半插入其后；靠近列表顶部会自动向上滚动。歌词编辑栏不会把段落编号写进正文。

**Imagine 和删除**：长按右键再拖动（触控板双指拖动，不必按下）。向右拖出左边蓝色的 Imagine，向左拖出右边红色的删除。右键点一下、不拖动，仍打开段落菜单。

**编辑栏**：高度随内容伸缩。光标在编辑栏里时，滚轮仍能滚外层页面。
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
先在设置里填写大模型的供应商网址和 API Key，模型名可以留空。建议用参数量更大的模型。

**入口**：
- **Imagine**（导出按钮左边）：处理整首歌
- **段落Imagine**（长按右键向右拖动，左边蓝色按钮；触控板双指拖动，不必按下）：只处理这一段

点开后选 **翻译**、**创意** 或 **注音**。

**翻译**：
- 选择目标语言，下次会记住
- 可以另外写要求；提示词也可以留空
- 没有歌词的段落会跳过，不会把笔记当成歌词
- 只接收并写回译文，不会把笔记误当成译文，也不改歌词和笔记

**创意**：
- 会根据这首歌已有的内容重写；跨语新增或改写有词段默认同时输出逐行译文、创作笔记以及（日语汉字）注音，改词后必须针对最终歌词重交译文
- **为什么有时没有译文**：当唱词与你的提示语言相同，或仅属同一语言的简繁／地区变体，或属于无词器乐段，或你明确要求「只要歌词／不要译文」时，才会省略默认译文（不同语言不因共享汉字或字母免译；同语免译不影响日语汉字注音）
- 执行前会再确认一次。改动可以用 Command+Z 撤回，模型仍可能写错
- 整首歌的创意默认「依照当前格式」，会按段落 ID 精确写回对应段落（不会因顺序错乱写反或错位覆盖）；如缺段、重段、未知 ID、错栏或缺少必需字段，应用会先保留原稿（至多自动做一次定向补全；仍不合格、取消或原稿已变时停下并指出段落和字段）
- **扩写时如何保留原段落**：改单段用段落 Imagine，整曲微调保持「依照当前格式」以原 ID 保留段落；若通过 Harness（MCP）扩写，可在原段前后新增段而不改动既有段落 ID、旧稿、笔记和读音
- 整首歌还可以让模型补上空白的歌名、语言、速度、调式和节拍。歌名写在标题，不写进灵感设定
- 段落Imagine的创意会把整首歌交给模型作参考，只写回当前这一段，好让文风一致
- 段落Imagine不能改整首歌或其他段落。遇到这种情况会停下来并提醒，不会写入

正在请模型处理时，按 `Command-Esc` 取消。取消的回复不会写进歌里。

处理某一段时，只在这一段里盖上浅红色遮罩，这段里面的编辑和其他操作都停用，其他段落仍可使用。处理整首歌时，每一段都盖上同样的浅红色遮罩。处理完成，或按 Command-Esc 中断后，遮罩消失，这些段落可以再操作。曲目库和设置不会被遮住。

整首歌处理期间，歌曲信息、灵感与设定、添加段落和段落重排也会停用。段落任务仍可编辑其他段落，回复只写入对应任务允许的内容。
"""),
        Section(icon: "link", title: "通过 Harness 操作曲库（MCP）", bodyMarkdown: """
**1. 开启 MCP 并配置示例歌**
新建《夜航灯》并写下两段歌词。打开「设置 → MCP 接入管理」，开启「启用 MCP」。在「查看 MCP 接入指南」中复制本机 IDE 对应格式的配置，粘贴后重载，随后在「统一权限」选定歌曲并允许写入。

任意支持 MCP stdio 的本机 IDE 均可接入。权限修改立即适用于全部连接。IDE 无法读取、导出或修改 API Key、模型端点或其他凭据。

查看接入文档和工作轮规则 · `MCP_CONNECT.md` · `workflow_get`

**2. 在 Codex 中请 AI 改第二段（遮罩、取消与日常编辑）**
在已连接的 **Codex CLI** 中直接用自然语言提需求，例如：「改写《夜航灯》的第二段，保留第一段和其余内容。」
- **为何出现遮罩**：Harness 开始写入时，Simple Melody 会先结束当前可提交的本机输入（若正在输入法组字或 BPM 尚未填完，会请对方稍等），为受影响的数据建立加密回滚点，并在所有窗口盖上「曲库编辑已锁定」遮罩，显示来源与待提交数量。这样可防止手改与 AI 草稿碰撞；所有改动先暂存，整轮完成时才一次写入正式曲库。
- **如何取消**：处理期间按 `Esc`、`⌘Esc`（`Command-Esc`），或点卡片上的「取消整轮」，就会放弃本轮草稿并解锁窗口，正式曲库保持原样（约两分钟无操作或断线也会自动取消并解锁）。
- **Imagine 的取消键不同**：应用内置的 **Imagine** 只在目标段落或编辑区盖上浅红色遮罩（曲目库与设置仍可操作），取消快捷键是 `⌘Esc`（`Command-Esc`），单按 `Esc` 不会取消 Imagine。
- **只读与手改体验**：只读查询授权范围内的曲目与目录时不会出现遮罩，不会打断浏览或构思。没有 Harness 写入进行时，你在应用里手动改词、重排和撤回完全和平常一样，改动留在本地。

**3. 把整首歌移到回收站（额外权限与本机核对）**
例如在 **Codex CLI** 中说：「把《夜航灯》移到回收站。」
- **需要额外权限**： 允许写入后，每次移到回收站仍须本机批准。
- **在 App 核对原曲与目录**：切回 Simple Melody 查看弹窗顶部的IDE 自报名称、单独列出的「对方填写的理由」，以及「正式曲库」一行中的正式曲名、卡上显示的目录路径、段落与灵感数量和稳定歌曲 ID（深层目录摘要可能会截断，核对时请结合稳定歌曲 ID 确认）。
- **同轮改名或换目录时看哪里**：若 AI 在同一轮里先改了《夜航灯》的草稿标题、目录或段落／灵感数量，弹窗会先列「正式曲库」的真实原曲，再另列一行「本轮草稿」的新标题、目录与数量，先对照原曲再决定。
- **拒绝与批准后等待提交**：点「拒绝」（或按 `Esc` / `⌘Esc`）会立即取消整轮未提交的改动，原曲留在原目录（约两分钟未响应也会过期取消）。点「移到回收站」只是在本轮中**暂存**移除，仍需等这一轮成功提交才会真正进入回收站；若提交前取消、过期或断线，原曲不会被移走。
- **一般搜索范围**：AI 常规搜索与列表只覆盖已授权的在库歌曲（按标题、艺术家、专辑和标签匹配），默认排除回收站与未授权目录。

**4. 更多删除审批、回收站只读、一般设置与本机防护**
- **删除歌词段落**： 默认每次询问。开启「允许自动删除段落」后包括最后一段。
- **独立删除注音与灵感**：勾选「申请删除注音」或「申请删除灵感」后，每次删除均须你在本机批准（不支持始终批准）。日常「编辑歌曲」可新增注音、原地改读音，或在改动不破坏原文字唯一归属时保留稳定 ID 自动平移，但不能借改词绕过删除审批或将旧注音改绑到另一处同字。
- **独立删除普通文件夹**：需文件夹或全库范围并勾选「申请删除普通文件夹」，每次均须本机批准（系统回收站及其子目录永不可删）。支持两种模式：**解散文件夹**（移除该目录，把直接子文件夹和歌曲移至上级目录或根目录）与**删除文件夹并移内容入回收站**（移除整个目录树并将其中歌曲移入回收站；含歌曲时须同时具备「申请移到回收站」）。核对卡会列出目标路径、目的地或受影响的完整子目录与曲目清单。
- **显式回收站只读**：另行勾选「回收站只读」后，仅当你明确要求查询回收站时，该来源才能只读查看回收站及其子目录中的曲目（可与在库曲目独立授权；不含写入或恢复权限，也不能混入写入工作轮草稿）。
- **申请修改一般设置**：勾选「可申请修改一般设置」后，该来源可在歌曲工作轮之外逐项申请调整**主题**、**字体大小**或**界面语言**（同样可独立授权）。每项都会弹出本机确认卡核对前后值，点击「应用此项设置」后生效。
- **重复申请限频与最近活动**： 密集请求可能触发冷却。最近活动保留最多 50 条本机连接和操作摘要。

**5. 整轮回滚与遇到冲突时怎么做**
写入提交后，你可以请提交该轮的**原桥接会话**（例如在 Codex 中说「回滚刚才那一轮改动」；仅原桥接会话可申请，仍须你在 App 弹窗确认），也可以直接在 Simple Melody 按 `⌘Z`（`Command+Z`）或点菜单「编辑 → 回滚 Harness 工作轮」，核对受影响的曲目、目录与稳定歌曲 ID 后点「回滚整轮」（点「取消」会维持现状并保留该轮回滚记录）。
- **后来手输了一行**：例如 AI 改完《夜航灯》第二段后，你又手输了一行歌词（或改了标题、调式、艺术家等字段）。第一次按 `⌘Z` 会先撤回你手输的内容；再按一次 `⌘Z` 才唤起 Harness 整轮确认。
- **Imagine 正在工作**：Imagine 与整轮回滚互斥。Imagine 运行期间，外部回滚申请会返回忙碌，本机 `⌘Z` 和菜单也不会执行回滚（若确认窗已打开又启动了 Imagine，点确认会提示在 Imagine 完成或取消后重试）。回滚记录仍会保留，等 Imagine 结束或按 `⌘Esc` 取消后再试；但若 Imagine 随后改写了该轮曲目，再回滚就会触发冲突。
- **目标已被改动**：如果该轮改过的歌曲后来又被编辑、移动，或原目录的原位置与相邻曲目顺序已变动，回滚会提示「无法回滚该轮」（部分曲库内容已变化，整轮保持原状），避免覆盖你的新改动。
- **整轮备份不可浏览**：应用自动为最近最多 10 轮写入保留私密加密回滚记录，**不可浏览或当文件打开**；若需要可查看和长期保存的副本，请使用「设置 → 数据管理 → 一键备份曲目库」。
- **遇到回滚冲突**：请**保留曲库现状**，核对改动（必要时先做一次完整备份）后手动调整；**不要让模型靠记忆重写旧稿**，以免原文、注音或曲目信息走样。
"""),
        Section(icon: "music.note.list", title: "歌词预览", bodyMarkdown: """
工具栏点歌词预览图标打开（与「灵感与设定」「设置」互斥）。

预览界面：
- 顶部显示歌曲标题 + 艺术家
- 段落列表：像音乐 App 的滚动歌词
- 当前激活段落用主题色 + 稍大字体高亮

**段落下的小字**（在设置里切换）：
- **笔记**：整段歌词下面跟一条灰色笔记
- **译文**：每一行歌词下面紧跟同一行的灰色译文。空行会占位，后面的行不会错位；多出来的译文行也会留下

**互动**：
- 编辑区点击段落 → 预览把该段顶到歌曲信息下面的分界线并高亮
- 预览双击段落 → 编辑区同样顶到分界线，段落闪烁，光标定位
"""),
        Section(icon: "square.and.arrow.up", title: "导入 / 导出", bodyMarkdown: """
**导出**：工具栏点「导出」按钮
- 「导出为文本文件（含全部信息）」→ 完整 `.smelody.txt`（元信息、歌词、注音、译文、笔记、灵感）
- 「按内容导出」：勾选歌词正文、翻译、注音、笔记、灵感设定、段落拍数后再导出。勾选段落拍数会写入 `Beats:`；取消勾选则不写这一行，歌曲节拍 `Beat:` 仍然保留。只勾段落拍数也可以导出。只勾注音时仍会带上歌词正文，否则读音对不上。未勾选的字段导入后为空，不会被编造
- 新文件使用带版本的文本格式，注音位置保存在 `Annotations:` 中。旧文件的 `Ruby:` 块仍可导入
- 文件夹 / 多选歌曲 → 批量导出（含全部信息）

**导入**：工具栏点「导入」按钮
- 支持 `.smelody.txt`
- 多选导入，自动按元信息重建歌曲
- 导入的歌曲默认在根目录，可手动归并到文件夹

**备份**：
- 多选歌曲 → 右键 → 「批量备份」
- 设置里也可以一键备份整个曲目库（含文件夹结构）
"""),
        Section(icon: "gearshape", title: "设置", bodyMarkdown: """
点工具栏齿轮，设置在**右边栏**打开，没有关闭按钮。再点一次，或改去灵感 / 预览即可离开。

**主题**：跟随系统 / 浅色 / 深色

**字体大小**：滑块只改文字大小，窗口和分栏宽度不变

**界面语言**：列表选择，可「跟随系统」。支持简体中文 / 繁體中文 / English / 日本語 / 한국어 / Español

**接入大模型**：供应商网址、模型名（可留空）、API Key。保存后可「测试连接」

**MCP 接入管理**： 启停本机 MCP、配置统一权限、查看公开接入文档、批准操作和管理 IDE 连接。

**数据管理**：删除前确认、一键备份曲目库

**技能炼成**：把词炼成 / 曲炼成 Skill 导出给能处理文件的模型使用

**帮助**：更新日志、本使用指南

**下载**：二级菜单里检查更新。启动时会安静查一次，只有发现新版本才提醒
"""),
        Section(icon: "arrow.counterclockwise", title: "完整备份与恢复", bodyMarkdown: """
设置 → 备份会保存整个曲库，包括文件夹、回收站、排序、日期和完整注音。选择备份目录里的 `library.smelody-backup.json`，点「恢复备份」并确认后替换当前曲库；替换前会自动保存旧曲库的完整副本，完成后会显示副本位置。旧 `.smelody.txt` 仍从「导入」进入，作为新作品，不恢复原 ID 或完整文件夹结构。新文本格式逐行保留空行、空位和多行灵感。API Key 保存在系统钥匙串；旧设置迁移失败时保留原值，可在设置中重试。

Harness（MCP）写入前自动保存的整轮加密备份仅用于整轮取消或回滚，**不可浏览**，也不会替代手动完整备份；恢复完整备份后，此前的 Harness 回滚记录与活动连接都会失效。
"""),

    ]

    // MARK: 繁體中文

    private static let zhtSections: [Section] = [
        Section(icon: "wand.and.stars", title: "快速上手", bodyMarkdown: """
Simple Melody 是一款 macOS 原生歌詞創作工具。打開後主視窗會鋪滿目前螢幕（選單列和 Dock 仍在），之後可以自己改大小。

**基本流程**：
1. 點工具列 `+ 新建歌曲`，或在左側右鍵新增
2. 中間區新增段落（Verse / Chorus / Bridge / ...）
3. 在段落內文裡寫歌詞，可加讀音，也可打開譯文
4. 右側「靈感與設定」記錄創作背景
5. 完成後點工具列「匯出」輸出 `.smelody.txt`

**快捷鍵**：
- `⌘N` 新建歌曲
- `⇧⌘N` 新建段落
- `⌘D` 把選中歌曲移到回收桶
- `⌘W` 關閉當前視窗
- 按住 `Command (⌘)` 點按段落的 − 或 +，每次減少或增加 1 拍
- `Command-Esc`（`⌘Esc`）取消正在進行的 Imagine
- `Esc` 或 `⌘Esc` 取消正在進行的 Harness（MCP）寫入輪次
- `Command+Z`（`⌘Z`）撤回手改；沒有更新的手改時，可喚起最近一輪 Harness 變更的本機回復確認（也可點「編輯 → 回復 Harness 工作輪次」）
"""),
        Section(icon: "rectangle.stack.fill", title: "三欄佈局", bodyMarkdown: """
**左側欄（曲目庫）**：
- 所有歌曲 / 資料夾 / 回收桶
- 單擊切換歌曲，右鍵彈出操作選單
- 多選（⌘點擊或⇧點擊）後右鍵彈出批次選單
- 拖動歌曲行可重排順序

**中間欄（編輯區）**：
- 歌曲元資訊（標題 / 藝人 / 語言 / BPM / 調式 / 節拍）
- 段落列表：每個段落可設定類型（Verse / Chorus / ...）
- 段落內文直接寫歌詞；有注音時假名顯示在漢字上方
- 匯出按鈕左邊是整首歌的 Imagine

**右側欄（靈感 / 歌詞預覽 / 設定）**：
- 三個入口互斥：靈感與設定、歌詞預覽、設定
- 靈感與設定：記錄創作動機、故事背景、參考資料
- 歌詞預覽：像音樂 App 一樣看完整歌詞
- 打開設定時右邊欄變寬，關掉後恢復
"""),
        Section(icon: "folder.fill", title: "資料夾管理", bodyMarkdown: """
**新建資料夾**：左側右鍵 → 「新建資料夾」

**操作**：
- 把歌曲拖到資料夾標題行（雙擊資料夾展開後再拖）
- 右鍵歌曲 → 「上移 / 下移」（列表內排序，不跨資料夾）
- 右鍵資料夾內歌曲 → 「移到其他資料夾」（單選）/「批量移到其他資料夾」（多選）
- 右鍵資料夾 → 「上移 / 下移」（資料夾間排序，未歸檔歌曲始終在資料夾上方）
- 右鍵資料夾 → 「歸併到資料夾」批次移動
- 右鍵資料夾 → 「解散資料夾」（歌曲回到根目錄）
- 右鍵資料夾 → 「刪除資料夾」（歌曲移到回收桶）
- 右鍵資料夾 → 「匯出資料夾」（匯出整個資料夾為 `.txt`）

**系統回收桶**：
- 固定在側欄底部（紅色 trash 圖示）
- 移到回收桶的歌曲可在回收桶裡**恢復**或**永久刪除**
- 二次確認後才真正永久刪除（不可恢復）

**多選**：⌘點擊或⇧點擊多選歌曲，右鍵彈出批次選單（備份 / 匯出 / 合併到新資料夾 / 合併到現有資料夾 / 移到回收桶）
"""),
        Section(icon: "character.bubble.fill", title: "歌詞編輯", bodyMarkdown: """
**段落類型**：Intro / Verse / Chorus / Bridge / Outro / 自訂。每種類型有獨立顏色、預設 tag 和圖示。

**注音**：假名顯示在漢字上方，歌詞本身仍是純文字。
- 點漢字改歌詞，點上方假名改注音
- 沒有注音的字上方不顯示假名
- 匯出會保留注音的具體位置、語言和來源；重複漢字也能準確往返
- 每段拍數寫在 `Beats:`。匯入匯出都會保留；沒寫這一行的舊檔仍能匯入

**段落拍數**　按住 `Command (⌘)`，用滑鼠或觸控式軌跡板點按段落中的 − 或 +，每次只改 1 拍。放開 Command 後再點，拍數會對齊到前後的完整小節。例如在 4/4 拍下，8 拍按住 ⌘ 點 − 變成 7 拍。放開 ⌘，點 − 到 4 拍，點 + 回到 8 拍。

**節拍器**　展開歌曲資訊，點拍號或 BPM 開啟節拍器。點數字輸入速度，或跟著旋律連點「Tap 測速」。點各拍可切換強拍、弱拍和靜音。試拍時可調整拍號、細分、音色、音量和觸控式軌跡板回饋。再點入口收起後仍會繼續打拍。只有點「儲存到歌曲」才會寫入速度和拍號。

**筆記和譯文**：點段落上的「筆記」或「譯文」。兩者不能同時展開。按住 Command 再點筆記、譯文或折疊，會對整首歌做同樣的打開或收起。

**折疊 / 展開**：點擊段落頭右側箭頭；雙擊段落標題行也可切換。

**跳到某一段**：無論從編輯區點過去，還是在預覽裡雙擊，這一段都會頂到歌曲資訊下面的分界線上。

**段落重排**：左鍵長按後拖動。拖到目標段上半插入其前、下半插入其後；靠近列表頂部會自動向上捲動。歌詞編輯欄不會把段落編號寫進正文。

**Imagine 和刪除**：長按右鍵再拖動（觸控板雙指拖動，不必按下）。向右拖出左邊藍色的 Imagine，向左拖出右邊紅色的刪除。右鍵點一下、不拖動，仍打開段落選單。

**編輯欄**：高度隨內容伸縮。游標在編輯欄裡時，滾輪仍能滾外層頁面。
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
先在設定裡填寫大型模型的供應商網址和 API Key，模型名可以留空。建議用參數量更大的模型。

**入口**：
- **Imagine**（匯出按鈕左邊）：處理整首歌
- **段落Imagine**（長按右鍵向右拖動，左邊藍色按鈕；觸控板雙指拖動，不必按下）：只處理這一段

點開後選 **翻譯**、**創意** 或 **注音**。

**翻譯**：
- 選擇目標語言，下次會記住
- 可以另外寫要求；提示詞也可以留空
- 沒有歌詞的段落會跳過，不會把筆記當成歌詞
- 只接收並寫回譯文，不會把筆記誤當成譯文，也不改歌詞和筆記

**創意**：
- 會根據這首歌已有的內容重寫；跨語新增或改寫有詞段預設同時輸出逐行譯文、創作筆記以及（日語漢字）注音，改詞後必須針對最終歌詞重交譯文
- **為什麼有時沒有譯文**：當唱詞與你的提示語言相同，或僅屬同一語言的簡繁／地區變體，或屬於無詞器樂段，或你明確要求「只要歌詞／不要譯文」時，才會省略預設譯文（不同語言不因共享漢字或字母免譯；同語免譯不影響日語漢字注音）
- 執行前會再確認一次。改動可以用 Command+Z 撤回，模型仍可能寫錯
- 整首歌的創意預設「依照當前格式」，會按段落 ID 精確寫回對應段落（不會因順序錯亂寫反或錯位覆蓋）；如缺段、重段、未知 ID、錯欄或缺少必需欄位，應用會先保留原稿（至多自動做一次定向補全；仍不合格、取消或原稿已變時停下並指出段落與欄位）
- **擴寫時如何保留原段落**：改單段用段落 Imagine，整曲微調保持「依照當前格式」以原 ID 保留段落；若透過 Harness（MCP）擴寫，可在原段前後新增段而不改動既有段落 ID、舊稿、筆記和讀音
- 整首歌還可以讓模型補上空白的歌名、語言、速度、調式和節拍。歌名寫在標題，不寫進靈感設定
- 段落Imagine的創意會把整首歌交給模型作參考，只寫回當前這一段，好讓文風一致
- 段落Imagine不能改整首歌或其他段落。遇到這種情況會停下來並提醒，不會寫入

正在請模型處理時，按 `Command-Esc` 取消。取消的回覆不會寫進歌裡。

處理某一段時，只在這一段裡蓋上淺紅色遮罩，這段裡面的編輯和其他操作都停用，其他段落仍可使用。處理整首歌時，每一段都蓋上同樣的淺紅色遮罩。處理完成，或按 Command-Esc 中斷後，遮罩消失，這些段落可以再操作。曲目庫和設定不會被遮住。

整首歌處理期間，歌曲資訊、靈感與設定、添加段落和段落重排也會停用。段落任務仍可編輯其他段落，回覆只寫入對應任務允許的內容。
"""),
        Section(icon: "link", title: "透過 Harness 操作曲庫（MCP）", bodyMarkdown: """
**1. 啟用 MCP 並設定範例歌曲**
新增《夜航燈》並寫下兩段歌詞。打開「設定 → MCP 接入管理」，啟用 MCP。從「查看 MCP 接入指南」複製本機 IDE 對應格式的設定，貼上後重新載入，再於「統一權限」指定歌曲並允許寫入。

任何支援 MCP stdio 的本機 IDE 均可接入。權限變更立即適用於所有連線。IDE 無法讀取、匯出或變更 API Key、模型端點或其他憑證。

檢視接入文件與工作輪次規則 · `MCP_CONNECT.md` · `workflow_get`

**2. 在 Codex 中請 AI 改第二段（遮罩、取消與日常編輯）**
在已連線的 **Codex CLI** 中直接用自然語言提需求，例如：「改寫《夜航燈》的第二段，保留第一段和其餘內容。」
- **為何出現遮罩**：Harness 開始寫入時，Simple Melody 會先結束目前可送出的本機輸入（若正在輸入法組字或 BPM 尚未填完，會請對方稍候），為受影響的資料建立加密回復點，並在所有視窗蓋上「曲庫編輯已鎖定」遮罩，顯示來源與待送出數量。這樣能避免手改與 AI 草稿衝突；所有變更先暫存，整輪完成時才一次寫入正式曲庫。
- **如何取消**：處理期間按 `Esc`、`⌘Esc`（`Command-Esc`），或點卡片上的「取消整輪」，就會放棄本輪草稿並解鎖視窗，正式曲庫維持原樣（約兩分鐘無回應或斷線也會自動取消並解鎖）。
- **Imagine 的取消鍵不同**：內建的 **Imagine** 只在目標段落或編輯區蓋上淺紅色遮罩（曲目庫與設定仍可操作），取消快捷鍵是 `⌘Esc`（`Command-Esc`），單按 `Esc` 不會中斷 Imagine。
- **唯讀與手改體驗**：唯讀查詢授權範圍內的曲目與資料夾時不會出現遮罩，不會打斷瀏覽或構思。沒有 Harness 寫入進行時，你在應用裡手動改詞、重排與撤回完全和平常一樣，改動留在本機。

**3. 把整首歌移到回收桶（額外權限與本機核對）**
例如在 **Codex CLI** 中說：「把《夜航燈》移到回收桶。」
- **需要額外權限**： 允許寫入後，每次移到回收桶仍須本機核准。
- **在 App 核對原曲與目錄**：切回 Simple Melody 查看彈窗頂部的IDE 自報名稱、單獨標示的「對方填寫的理由」，以及「正式曲庫」一行顯示的正式曲名、卡片上顯示的目錄路徑、段落與靈感數量和穩定歌曲 ID（深層目錄摘要可能截斷，請一併核對穩定歌曲 ID）。
- **同輪改名或換目錄時看哪裡**：若 AI 在同一輪裡先改了《夜航燈》的草稿名稱、換了資料夾或增減了段落／靈感，彈窗會先列「正式曲庫」的真實原曲，再另列一行「本輪草稿」的新名稱、路徑與數量，請先核對原曲再決定。
- **拒絕與核准後等待送出**：點「拒絕」（或按 `Esc` / `⌘Esc`）會立即取消整輪未送出的變更，原曲留在原資料夾（約兩分鐘未處理也會過期取消）。點「移到回收桶」只會在本輪中**暫存**移除，仍須等這一輪成功送出才會真正進入回收桶；若送出前取消、過期或斷線，原曲不會被移走。
- **一般搜尋範圍**：AI 的常規曲目搜尋與清單只涵蓋已授權的在庫歌曲（依標題、藝人、專輯與標籤比對），預設略過回收桶與未授權資料夾。

**4. 更多刪除核准、回收桶唯讀、一般設定與本機防護**
- **刪除歌詞段落**： 預設每次詢問。開啟「允許自動刪除段落」後包含最後一段。
- **獨立刪除注音與靈感**：勾選「申請刪除注音」或「申請刪除靈感」後，每次刪除均須你在本機逐次核准（不支援一律核准）。日常「編輯歌曲」可新增注音、原地修改讀音，或在改動不破壞原文字唯一歸屬時保留穩定 ID 自動平移，但不可藉改詞繞過刪除核准或將舊注音改綁到另一處同字。
- **獨立刪除一般資料夾**：需資料夾或全曲庫範圍並勾選「申請刪除一般資料夾」，每次均須本機核准（系統回收桶及其子資料夾永不可刪）。支援兩種模式：**解散資料夾**（移除該資料夾，將直接子資料夾與歌曲移至上層資料夾或根目錄）與**刪除資料夾並將內容移至回收桶**（移除整個資料夾樹並將其中歌曲移入回收桶；含歌曲時須同時具備「申請移到回收桶」）。核對卡會列出目標路徑、目的地或受影響的完整子資料夾與曲目清單。
- **明確回收桶唯讀**：另行勾選「回收桶唯讀」後，僅當你明確要求查詢回收桶時，該來源才能唯讀檢視回收桶及其子資料夾中的曲目（可與在庫曲目獨立授權；不含寫入或恢復權限，亦不可混入寫入工作輪次草稿）。
- **申請變更一般設定**：勾選「可申請變更一般設定」後，該來源可在歌曲工作輪次之外逐項申請調整**主題**、**字體大小**或**介面語言**（同樣可獨立授權）。每項都會彈出本機確認卡核對前後值，點擊「套用此項設定」後生效。
- **重複申請限頻與最近活動**： 密集要求可能觸發冷卻。最近活動保留最多 50 筆本機連線與操作摘要。

**5. 整輪回復與遇到衝突時怎麼做**
寫入送出後，你可以請送出該輪的**原橋接工作階段**（例如在 Codex 中說「回復剛才那一輪變更」；僅原橋接工作階段可申請，仍須你在 App 彈窗確認），也可以直接在 Simple Melody 按 `⌘Z`（`Command+Z`）或點選單「編輯 → 回復 Harness 工作輪次」，核對受影響的曲目、目錄與穩定歌曲 ID 後點「回復整輪」（點「取消」會維持現狀並保留該輪回復記錄）。
- **後來手輸了一行**：例如 AI 改完《夜航燈》第二段後，你又手動多寫了一行歌詞（或改了標題、調式、藝人等欄位）。第一次按 `⌘Z` 會先撤回剛手輸的內容；再按一次 `⌘Z` 才會喚起 Harness 整輪回復確認。
- **Imagine 正在工作**：內建 Imagine 與整輪回復互斥。Imagine 執行期間，外部回復申請會回傳忙碌，本機 `⌘Z` 與選單也不會執行回復（若確認視窗開啟後啟動了 Imagine，點確認會提示在 Imagine 完成或取消後重試）。回復記錄仍會保留，等 Imagine 結束或按 `⌘Esc` 取消後再試；但若 Imagine 隨後寫入了該輪曲目的新內容，之後回復就會觸發衝突。
- **目標已被改動**：如果該輪修改過的歌曲之後又被編輯、移動，或原資料夾的原位置與相鄰曲目順序已變動，回復會提示「無法回復該輪」（部分曲庫內容已變更，整輪保持原狀），避免覆蓋你的新改動。
- **整輪備份不可瀏覽**：應用自動為最近最多 10 輪寫入保留私密加密回復記錄，**不可瀏覽或當成檔案開啟**；若需要可查看和長期保存的副本，請使用「設定 → 資料管理 → 一鍵備份曲目庫」。
- **遇到回復衝突**：請**保留曲庫現狀**，先核對差異（必要時先做一次完整備份）再手動調整；**不要讓模型憑記憶重寫舊稿**，以免原文、注音或曲目資訊失準。
"""),
        Section(icon: "music.note.list", title: "歌詞預覽", bodyMarkdown: """
工具列點歌詞預覽圖示開啟（與「靈感與設定」「設定」互斥）。

預覽介面：
- 頂部顯示歌曲標題 + 藝人
- 段落列表：像音樂 App 的捲動歌詞
- 當前啟用段落用主題色 + 稍大字體高亮

**段落下的小字**（在設定裡切換）：
- **筆記**：整段歌詞下面跟一條灰色筆記
- **譯文**：每一行歌詞下面緊跟同一行的灰色譯文。空行會佔位，後面的行不會錯位；多出來的譯文行也會留下

**互動**：
- 編輯區點擊段落 → 預覽把該段頂到歌曲資訊下面的分界線並高亮
- 預覽雙擊段落 → 編輯區同樣頂到分界線，段落閃爍，游標定位
"""),
        Section(icon: "square.and.arrow.up", title: "匯入 / 匯出", bodyMarkdown: """
**匯出**：工具列點「匯出」按鈕
- 「匯出為文本檔（含全部資訊）」→ 完整 `.smelody.txt`（元資訊、歌詞、注音、譯文、筆記、靈感）
- 「按內容匯出」：勾選歌詞正文、翻譯、注音、筆記、靈感設定、段落拍數後再匯出。勾選段落拍數會寫入 `Beats:`；取消勾選則不寫這一行，歌曲節拍 `Beat:` 仍然保留。只勾段落拍數也可以匯出。只勾注音時仍會帶上歌詞正文，否則讀音對不上。未勾選的欄位匯入後為空，不會被編造
- 新檔案使用帶版本的文字格式，注音位置保存在 `Annotations:` 中。舊檔的 `Ruby:` 區塊仍可匯入
- 資料夾 / 多選歌曲 → 批次匯出（含全部資訊）

**匯入**：工具列點「匯入」按鈕
- 支援 `.smelody.txt`
- 多選匯入，自動按元資訊重建歌曲
- 匯入的歌曲預設在根目錄，可手動歸併到資料夾

**備份**：
- 多選歌曲 → 右鍵 → 「批次備份」
- 設定裡也可以一鍵備份整個曲目庫（含資料夾結構）
"""),
        Section(icon: "gearshape", title: "設定", bodyMarkdown: """
點工具列齒輪，設定在**右邊欄**打開，沒有關閉按鈕。再點一次，或改去靈感 / 預覽即可離開。

**主題**：跟隨系統 / 淺色 / 深色

**字體大小**：滑桿只改文字大小，視窗和分欄寬度不變

**介面語言**：列表選擇，可「跟隨系統」。支援簡體中文 / 繁體中文 / English / 日本語 / 한국어 / Español

**接入大型模型**：供應商網址、模型名（可留空）、API Key。儲存後可「測試連接」

**MCP 接入管理**： 啟停本機 MCP、設定統一權限、檢視公開接入文件、核准操作與管理 IDE 連線。

**資料管理**：刪除前確認、一鍵備份曲目庫

**技能煉成**：把詞煉成 / 曲煉成 Skill 匯出給能處理檔案的模型使用

**說明**：更新日誌、本使用指南

**下載**：二級選單裡檢查更新。啟動時會安靜查一次，只有發現新版本才提醒
"""),
        Section(icon: "arrow.counterclockwise", title: "完整備份與還原", bodyMarkdown: """
設定 → 備份會儲存整個曲庫，包括資料夾、回收桶、排序、日期和完整注音。選擇備份目錄的 `library.smelody-backup.json`，按「還原備份」並確認後取代目前曲庫；取代前會自動保留舊曲庫的完整副本，完成後顯示副本位置。舊 `.smelody.txt` 仍經「匯入」作為新作品，不還原原 ID 或完整資料夾結構。新文字格式逐行保留空行和多行靈感。API Key 儲存在系統鑰匙圈；遷移失敗時保留舊值，可在設定中重試。

Harness（MCP）寫入前自動建立的整輪加密備份僅供整輪取消或回復，**不可瀏覽**，也不會取代手動完整備份；還原完整備份後，先前的 Harness 回復記錄與進行中連線都會失效。
"""),

    ]

    // MARK: 英语

    private static let enSections: [Section] = [
        Section(icon: "wand.and.stars", title: "Quick Start", bodyMarkdown: """
Simple Melody is a native macOS lyric-writing app. The main window fills the screen when it opens (menu bar and Dock stay). You can resize it afterward.

**Basic workflow**:
1. Click `+ New Song` in the toolbar (or right-click in the sidebar)
2. Add sections (Verse / Chorus / Bridge / ...) in the middle pane
3. Write lyrics; furigana sits above kanji, or open translation
4. Use the right pane "Ideas" for creative background
5. Export to `.smelody.txt` when done

**Keyboard shortcuts**:
- `⌘N` new song
- `⇧⌘N` new section
- `⌘D` move selected songs to Trash
- `⌘W` close current window
- Hold `Command (⌘)` and click − or + on a section to change its length by one beat
- `Command-Esc` (`⌘Esc`) cancel an in-flight Imagine
- `Esc` or `⌘Esc` cancel an active Harness (MCP) write round
- `Command+Z` (`⌘Z`) undoes manual edits first; when no newer manual edit is pending, opens local confirmation to roll back the latest Harness round (also in Edit → Roll Back Harness Changes)
"""),
        Section(icon: "rectangle.stack.fill", title: "Three-Pane Layout", bodyMarkdown: """
**Left (Library)**:
- All songs / folders / Trash
- Click to switch; right-click for actions
- Multi-select with ⌘/⇧ click, then right-click for batch menu
- Drag songs to reorder

**Middle (Editor)**:
- Song metadata (title / artist / language / BPM / key / beat)
- Section list with types (Verse / Chorus / ...)
- Lyrics editor; furigana sits above the kanji when present
- Imagine for the whole song sits to the left of Export

**Right (Ideas / Lyrics Preview / Settings)**:
- The three entries are mutually exclusive
- Ideas: capture creative background
- Lyrics Preview: read complete lyrics like a music app
- Opening Settings widens the column; leaving it restores the width
"""),
        Section(icon: "folder.fill", title: "Folders & Trash", bodyMarkdown: """
**Create folder**: right-click in sidebar → New Folder

**Operations**:
- Drag songs onto a folder header
- Right-click song → Move Up / Move Down (within list, no cross-folder)
- Right-click song in folder → Move to Other Folder (single) / Batch Move to Other Folder (multi)
- Right-click folder → Move Up / Move Down (between folders; unarchived songs always stay above folders)
- Right-click folder → Move to Folder (batch)
- Right-click folder → Disband (songs back to root)
- Right-click folder → Delete (songs move to Trash)
- Right-click folder → Export Folder

**Trash**:
- Always at the bottom of the sidebar (red trash icon)
- Restore or permanently delete from Trash
- Permanent delete requires double confirmation (irreversible)

**Multi-select**: ⌘/⇧ click songs, right-click for batch menu
"""),
        Section(icon: "character.bubble.fill", title: "Lyric Editing", bodyMarkdown: """
**Section types**: Intro / Verse / Chorus / Bridge / Outro / Custom. Each type has its own color, default tag, and icon.

**Pronunciation**: kana sits above the kanji; the lyric text stays plain.
- Click the kanji to edit lyrics; click the kana above to edit a reading
- Characters without a reading show no furigana
- Export preserves each reading’s exact position, language and source, including repeated characters
- Each section's beat count is a `Beats:` line. Import and export keep it. Old files without that line still import

**Section beats**  Hold `Command (⌘)` and click the − or + button in a section to change its length by one beat. Release Command to move to the previous or next bar boundary. In 4/4, ⌘-click − to go from 8 to 7 beats. From 7, a regular click on − gives 4 and + gives 8.

**Metronome**  Expand song details and click the meter or BPM. Click the number to type a tempo or click Tap Tempo in time with the melody. Click a beat to cycle through strong, weak and silent. Try different meters, subdivisions, sounds, volume and trackpad feedback. Click the meter again to close the panel while the beat continues. Only Save to Song writes the tempo and meter to the song.

**Notes and translation**: open Notes or Translation on a section. They cannot both be open. Hold Command and click notes, translation, or collapse to do the same on the whole song.

**Collapse/Expand**: click the arrow on the section header; double-click also toggles.

**Jump to a section**: clicking one in the editor, or double-clicking it in the preview, puts that section on the divider under the song info.

**Reorder**: long-press with the left button, then drag. Drop on the top half of a section to insert before it, the bottom half to insert after; the list auto-scrolls near the top. The lyrics editor never pastes a section id into the text.

**Imagine and delete**: long-press the right button, then drag (a two-finger drag on a trackpad, no press). Dragging right reveals the blue Imagine button on the left; dragging left reveals the red delete button on the right. A right-click without a drag still opens the section menu.

**Editor height** grows with content. Scrolling the mouse while the cursor is in the editor still scrolls the outer page.
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
Fill in the provider URL and API key in Settings first. The model name may be empty. A larger-parameter model is recommended.

**Where to start**:
- **Imagine** (left of Export): the whole song
- **Section Imagine** (right-button long-press drag to the right, blue button on the left; two-finger drag on a trackpad, no press): only that section

Choose **Translation**, **Creative**, or **Furigana**.

**Translation**:
- Pick a target language; it is remembered next time
- Extra instructions are optional; the prompt may be empty
- Sections with no lyrics are skipped; notes are not treated as lyrics
- Only accepts and writes back the Translation field—notes are never saved as a translation, and lyrics and notes stay untouched

**Creative**:
- Rewrites from what the song already contains; new or revised cross-language sung sections default to requiring line-by-line translations, actionable notes, and (for Japanese kanji) furigana readings, and rewritten lyrics require a fresh translation matching the final text
- **Why a translation is sometimes omitted**: default translation is skipped only when the lyrics match your prompt language (or an orthographic/regional variant of the same language), on lyricless instrumental sections, or when you explicitly ask for lyrics only / no translation (different languages never skip translation just because they share kanji or Latin letters, and same-language exemption never skips Japanese furigana)
- Asks for confirmation first. Command+Z can undo the change. The model may still write it wrong
- Whole-song Creative defaults to Follow current format and matches replies by section ID (never overwriting the wrong section if blocks arrive out of order); missing, duplicate, unknown, misplaced, or incomplete fields keep your original draft intact (at most one targeted repair pass runs before stopping and naming the affected section and field)
- **How to preserve existing sections when expanding**: use Section Imagine to edit a single section, keep Follow current format checked for whole-song revisions so section IDs stay intact, or add new sections around existing ones via Harness (MCP) without touching prior section IDs, lyrics, notes, or readings
- Whole-song Creative can fill a blank title, language, tempo, key, and meter. The title goes in the title field, not Ideas
- Section Imagine Creative sends the whole song for style and writes back only the current section
- Section Imagine cannot change the whole song or other sections. It stops with an alert and writes nothing

While the model is working, press `Command-Esc` to cancel. A cancelled reply is not written into the song.

While Imagine works on one section, only that section shows a light red mask and rejects edits and other actions inside it. Other sections stay usable. A whole-song request puts the same light red mask on every section. When it finishes, or you cancel with Command-Esc, the mask is gone and those sections accept input again. The song list and settings are not masked.

Whole-song requests also disable song information, ideas and settings, adding sections, and reordering sections. Section requests keep other sections editable, and replies update only the fields allowed for that task.
"""),
        Section(icon: "link", title: "Working with a Harness (MCP)", bodyMarkdown: """
**1. Enable MCP and share the sample song**
Create *Night Beacon* with two lyric sections. Open Settings → MCP Access Management, turn on Enable MCP, and open View MCP Setup Guide. Copy the format for your local IDE, paste it and reload its configuration. Choose the song under Shared Permissions, and allow writing.

Any local IDE supporting MCP stdio can connect. Permission changes apply immediately to every connection. IDEs cannot read, export, or change API keys, model endpoints, or other credentials.

Read the setup guide and work-round rules · `MCP_CONNECT.md` · `workflow_get`

**2. Ask Codex to revise section 2 (lock mask, canceling, and everyday editing)**
In your connected **Codex CLI** session, ask in natural language, for example: "Rewrite the second section of *Night Beacon* and keep the first section and everything else unchanged."
- **Why the lock mask appears**: When a Harness begins a write round, Simple Melody finishes any committable local input (if you are mid-IME composition or entering an incomplete BPM, it asks the Harness to wait), saves an encrypted local rollback backup of the affected data, and places a **Library Editing Locked** overlay across Simple Melody windows showing the source and pending counts. This prevents manual edits from colliding with the AI's staged draft; changes are saved atomically only when the round finishes.
- **How to cancel**: Press `Esc`, `⌘Esc` (`Command-Esc`), or click **Cancel the Round** at any time to discard the unsubmitted draft and unlock the windows without touching the saved library (roughly 2 minutes of inactivity or a disconnect also cancels and unlocks).
- **Imagine uses its own shortcut**: Built-in **Imagine** shows a light red mask only over the active section or song editor (leaving the sidebar and Settings unlocked) and cancels with `⌘Esc` (`Command-Esc`); plain `Esc` does not cancel Imagine.
- **Read-only queries and manual editing**: Read-only queries on authorized songs or folders never show the lock mask and never interrupt your work. Whenever no Harness write round is active, manual lyric editing, reordering, and undo work just as usual and stay strictly local.

**3. Move a whole song to Trash (extra permission and local review)**
Suppose you ask in **Codex CLI**: "Move *Night Beacon* to Trash."
- **Extra permission required**: Turn on **Allow Writing and Editing**. Approve every move to Trash on this Mac.
- **Review the saved title, folder path, and stable ID in the app**: Switch back to Simple Melody and inspect the native confirmation sheet: the name reported by the IDE at the top, the separately labeled **Reason provided by the source**, and the **Saved library** line showing the official title, the folder path displayed on the card, section and idea counts, and the stable song ID (very deep paths may be shortened in the summary, so check the stable song ID as well).
- **If the song was renamed or moved in the same round**: When a song has staged changes earlier in the same round (such as a draft rename, folder move, or added sections/ideas), the sheet lists **Saved library** first and then a separate **Current draft** line with the staged title, path, and counts so you can verify the real song before approving.
- **Denying vs. approving and waiting for commit**: Click **Deny** (or press `Esc` / `⌘Esc`) to refuse and cancel the entire unsubmitted round—the saved song stays where it is (unanswered prompts also expire after about 2 minutes and cancel the round). Clicking **Move to Trash** only **stages** the move inside the round; the song moves to Trash only after the Harness finishes and commits the round. If the round is canceled, expires, or disconnects before commit, the song stays untouched.
- **Ordinary search scope**: Routine MCP listing and search cover only authorized in-library songs (matching title, artist, album, and tags) and skip Trash and unauthorized folders automatically.

**4. Additional deletion approvals, explicit Trash reading, general settings, and local safeguards**
- **Delete lyric sections**: Approval is required by default. Automatic section deletion also covers the last section.
- **Delete readings and ideas independently**: **Request Reading Deletion** and **Request Idea Deletion** always require per-request local approval (never Always Approve). Routine **Edit Songs** can add readings, update phonetics in place, or preserve stable IDs across unambiguous text shifts, but it cannot bypass reading deletion approval or reassign an existing reading ID to another occurrence of the same character.
- **Delete regular folders independently**: **Request Folder Deletion** requires **Specific Folder** or **Entire Library** scope and always requires local approval (the system Trash and its subfolders can never be deleted). It supports two modes: **Disband Folder** (removes the folder and moves direct subfolders and songs up to the parent folder or root) and **Delete Folder and Move Contents to Trash** (removes the entire subtree and moves all contained songs to Trash; requires **Request Move to Trash** as well when songs are present). The confirmation sheet lists the target path, destination, or full affected subtree before you decide.
- **Explicit Read-only Trash access**: Enable **Read-only Trash access** separately when you want a source to inspect Trash and its subfolders only on explicit Trash queries (can be granted without active-library access; read-only only, never restores or mixes into write-round drafts).
- **Allow requests to change general settings**: Enable **Allow requests to change general settings** to let a source request individual changes to **Theme**, **Font Size**, or **Display Language** outside a song write round (can also be granted independently). Every request shows the before/after values on a local confirmation sheet and applies only when you click **Apply This Change**.
- **Repeated request rate limiting and Recent Activity**: Repeated requests can trigger a cooldown. Recent Activity retains up to 50 local connections and operation summaries.

**5. Whole-round rollback and handling conflicts**
After a round commits, you can either ask the **original bridge session** that committed the round (for example, tell Codex to roll back that round; the same bridge session can request it, and Simple Melody still asks for your local confirmation) or trigger rollback directly in Simple Melody with `⌘Z` (`Command+Z`) or **Edit → Roll Back Harness Changes**. Review the listed songs, folder paths, and stable IDs, then click **Roll Back All Changes** (clicking **Cancel** keeps the current library and leaves the rollback record available).
- **You typed a line manually afterward**: Suppose after the AI updated section 2 of *Night Beacon*, you typed another lyric line (or edited metadata such as title, key, artist, tags, or BPM). The first `⌘Z` undoes your manual edit; pressing `⌘Z` again brings up the Harness whole-round rollback confirmation.
- **Imagine is working**: Built-in Imagine and whole-round rollback are mutually exclusive. While Imagine is running, a Harness rollback request returns busy and `⌘Z` or the menu will not run the rollback (if Imagine starts while the confirmation dialog is already open, confirming asks you to retry after Imagine finishes or is canceled). The rollback record stays available once Imagine finishes or you cancel it with `⌘Esc`—though if Imagine saves changes to a song from that round, rolling back that round later will hit a conflict.
- **Target has already changed**: If a song from that round was later edited or moved, or its original folder slot or neighboring order changed, rollback stops with **Could Not Roll Back** (*Some library content has changed. The round remains intact.*) so your newer edits are never overwritten.
- **Round backups are not browsable**: Simple Melody automatically keeps encrypted private rollback records for up to the 10 most recent write rounds. These records are not browsable as files; for browsable long-term archives, use **Settings → Data → One-Click Backup Library**.
- **If a rollback conflict happens**: Keep the library as it is, inspect what changed (taking a full library backup first if helpful), and adjust manually. Do not ask the model to rewrite the old draft from memory—it may alter wording, readings, or metadata.
"""),
        Section(icon: "music.note.list", title: "Lyrics Preview", bodyMarkdown: """
Click the lyrics-preview icon in the toolbar (mutually exclusive with Ideas and Settings).

Preview shows:
- Song title + artist at the top
- Section list with scroll-spy highlighting
- The active section uses accent color and a slightly larger font

**Small text under a section** (chosen in Settings):
- **Notes**: one gray notes caption under the whole lyric block
- **Translation**: each lyric line is paired with the gray translation line at the same index. Blank translation lines keep later lines aligned; extra translation lines are kept

**Interaction**:
- Click a section in the editor → the preview puts it on the divider under the song info and highlights it
- Double-click a section in preview → the editor puts it on that same divider, then flashes and focuses the cursor
"""),
        Section(icon: "square.and.arrow.up", title: "Import / Export", bodyMarkdown: """
**Export**: click Export in the toolbar
- Export as text (all information) → a full `.smelody.txt` (metadata, lyrics, furigana, translation, notes, ideas)
- Export by content: check lyrics, translation, furigana, notes, ideas, and the section beat count, then export. Checking the section beat count writes `Beats:`. Unchecking it omits that line, while the song meter `Beat:` stays. Checking only the section beat count is enough to export. Furigana-only still includes the lyric body so readings can attach. Unchecked fields import as empty and are not invented
- New files use a versioned text format with exact reading positions in `Annotations:`. Legacy `Ruby:` blocks still import
- Folder / multi-select → batch export (all information)

**Import**: click Import in the toolbar
- Supports `.smelody.txt`
- Multi-select import; songs land in the root by default

**Backup**:
- Multi-select songs → right-click → Batch Backup
- Settings can also back up the whole library, including folders
"""),
        Section(icon: "gearshape", title: "Settings", bodyMarkdown: """
Click the toolbar gear. Settings opens in the **right column** and has no close button. Click the gear again, or switch to Ideas / Preview, to leave.

**Theme**: Follow System / Light / Dark

**Font size**: the slider changes text only; windows and column widths stay put

**Interface language**: a list, plus Follow System. Simplified Chinese / Traditional Chinese / English / 日本語 / 한국어 / Español

**LLM**: provider URL, model name (optional), API key. Save, then Test connection

**MCP Access Management**: Enable the local service, set shared permissions, read the public guide, approve requests, and manage IDE connections.

**Data**: confirm before delete; one-click library backup

**Skill Integrated**: export Lyric Forge / Music Forge skills to a model that can handle files

**Help**: Changelog, this Usage Guide

**Download**: a second-level menu checks for updates. Launch checks quietly and only alerts when a new version exists
"""),
        Section(icon: "arrow.counterclockwise", title: "Complete Backup and Restore", bodyMarkdown: """
Settings → Backup saves the whole library, including folders, Trash, order, dates and complete readings. Choose `library.smelody-backup.json` from the backup folder and confirm Restore Backup to replace the current library. A complete copy of the previous library is saved first, and its location is shown afterward. Legacy `.smelody.txt` files still use Import to create new works; they do not restore original IDs or complete folder structure. New text files preserve blank lines and multiline ideas. API keys are stored in the system Keychain. Failed migrations retain the previous value and can be retried in Settings.

Encrypted per-round backups created during Harness (MCP) writes are private to Simple Melody for whole-round cancellation or rollback only—they are not browsable and do not replace a full library backup. Restoring a full backup clears prior Harness rollback records and ends active MCP sessions.
"""),

    ]

    // MARK: 日本語

    private static let jaSections: [Section] = [
        Section(icon: "wand.and.stars", title: "クイックスタート", bodyMarkdown: """
Simple Melody は macOS ネイティブの歌詞作成ツールです。起動するとメインウィンドウが画面いっぱいに開きます（メニューバーと Dock はそのまま）。あとからサイズは変えられます。

**基本フロー**:
1. ツールバーの `+ 新規作成` をクリック
2. 中央エリアでセクション（Verse / Chorus / ...）を追加
3. 歌詞を書き、フリガナや訳文を付けられます
4. 右側の「アイデアと設定」で創作背景を記録
5. 完了後ツールバーの「エクスポート」で `.smelody.txt` を出力

**ショートカット**:
- `⌘N` 新規作成
- `⇧⌘N` 新規セクション
- `⌘D` 選択中の楽曲をゴミ箱へ
- `⌘W` 現在のウィンドウを閉じる
- `Command (⌘)` を押しながらセクションの − または + をクリックすると、1 拍ずつ調整できます
- `Command-Esc`（`⌘Esc`）進行中の Imagine を中止
- `Esc` または `⌘Esc` 進行中の Harness（MCP）書き込み作業を取り消す
- `Command+Z`（`⌘Z`）手編集を先に取り消します。それより新しい手編集がないときは、直近の Harness 変更をまとめて戻す確認を開きます（メニューの「編集 → Harness の一連の変更を戻す」も使用可能）
"""),
        Section(icon: "rectangle.stack.fill", title: "3 カラムレイアウト", bodyMarkdown: """
**左カラム（ライブラリ）**:
- 全楽曲 / フォルダ / ゴミ箱
- クリックで楽曲切替、右クリックで操作メニュー
- ⌘ / ⇧ クリックで複数選択後、右クリックでバッチメニュー
- ドラッグで楽曲並び替え

**中央カラム（エディタ）**:
- 楽曲メタ情報（タイトル / アーティスト / 言語 / BPM / キー / 拍子）
- セクションリスト
- 歌詞テキストエディタ。ふりがながあるときは漢字の上に出ます
- 書き出しボタンの左が曲全体の Imagine

**右カラム（アイデア / 歌詞プレビュー / 設定）**:
- 3 つは排他
- アイデアと設定：創作背景
- 歌詞プレビュー：音楽アプリのように歌詞全体を表示
- 設定を開くと右カラムが広くなり、閉じると戻ります
"""),
        Section(icon: "folder.fill", title: "フォルダとゴミ箱", bodyMarkdown: """
**フォルダ作成**: 左側で右クリック → 新規フォルダ

**操作**:
- 楽曲をフォルダヘッダーにドラッグ
- 右クリック楽曲 → 上に移動 / 下に移動（リスト内並べ替え、フォルダ間移動なし）
- 右クリック フォルダ内楽曲 → 別のフォルダに移動（単選）/ 一括で別のフォルダに移動（複数選択）
- 右クリック フォルダ → 上に移動 / 下に移動（フォルダ間並べ替え、未アーカイブ楽曲は常にフォルダより上）
- 右クリック → フォルダに統合（バッチ）
- 右クリック → フォルダ解散（楽曲をルートに戻す）
- 右クリック → フォルダ削除（楽曲をゴミ箱へ）
- 右クリック → フォルダエクスポート

**ゴミ箱**:
- サイドバー最下部（赤いアイコン）
- 復元または完全削除
- 完全削除は二重確認が必要（復元不可）

**複数選択**: ⌘ / ⇧ クリック
"""),
        Section(icon: "character.bubble.fill", title: "歌詞編集", bodyMarkdown: """
**セクションタイプ**: Intro / Verse / Chorus / Bridge / Outro / カスタム。各タイプに固有の色・タグ・アイコンがあります。

**フリガナ**: 仮名は漢字の上に出ます。歌詞そのものはプレーンテキストのままです。
- 漢字をクリックすると歌詞を直し、上の仮名をクリックすると読みを直します
- ふりがなのない字の上には仮名を出しません
- 読みの位置、言語、生成元を保持して書き出すため、同じ漢字が繰り返されても正確に読み込めます
- 各セクションの拍数は `Beats:` 行です。読み込みと書き出しで残ります。この行がない旧ファイルも読み込めます

**セクションの拍数**　`Command (⌘)` を押しながらセクションの − または + をクリックすると 1 拍ずつ変わります。キーを放すと前後の小節の区切りに揃います。例えば 4/4 の 8 拍から ⌘ を押して − をクリックすると 7 拍です。7 拍で ⌘ を放して − をクリックすると 4 拍、+ なら 8 拍になります。

**メトロノーム**　曲の情報を展開し、拍子か BPM をクリックします。数字をクリックしてテンポを入力するか、曲に合わせて「タップテンポ」を数回クリックします。各拍をクリックすると強拍・弱拍・無音が切り替わります。拍子、細分、音色、音量、トラックパッドの触覚フィードバックを試せます。もう一度拍子をクリックして閉じても再生は続きます。「曲に保存」を押したときだけテンポと拍子が曲に反映されます。

**メモと訳文**: セクションの「メモ」または「訳文」を開きます。同時には開けません。Command を押しながらメモ、訳文、折りたたみを押すと、曲全体が同じ開閉になります。

**折りたたみ / 展開**: セクションヘッダーの矢印をクリック。ダブルクリックでも切替。

**セクションへ移動**: エディタで選ぶか、プレビューでダブルクリックすると、そのセクションは曲情報の下の区切り線に揃います。

**並べ替え**：左ボタンを長押ししてからドラッグします。上半分にドロップするとその前、下半分だとその後へ挿入。リスト上部付近では自動で上スクロールします。歌詞エディタにセクション ID は入りません。

**Imagine と削除**：右ボタンを長押ししてからドラッグします（トラックパッドは二本指ドラッグ、押し込み不要）。右へ動かすと左の青い Imagine、左へ動かすと右の赤い削除が出ます。ドラッグしない右クリックは、これまでどおりセクションメニューです。

**エディタの高さ**は内容に合わせて伸びます。カーソルがエディタ内でもホイールでページ全体をスクロールできます。
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
先に設定でプロバイダ URL と API キーを入れてください。モデル名は空でも構いません。パラメータの大きいモデルを勧めます。

**入口**:
- **Imagine**（書き出しの左）：曲全体
- **段落Imagine**（右ボタンの長押しを右へドラッグ、左の青いボタン。トラックパッドは二本指ドラッグ、押し込み不要）：そのセクションだけ

**翻訳**、**創作**、**ふりがな** を選べます。

**翻訳**:
- 訳す言語を選び、次回もその言語が選ばれます
- 追加の要望は任意。プロンプトは空でも構いません
- 歌詞のないセクションは飛ばし、メモを歌詞扱いしません
- Translation 欄だけを受け取って書き戻し、メモを訳文として保存することはありません（歌詞とメモも変わりません）

**創作**:
- 曲にある内容から書き直します。別言語で歌詞を新設・改稿したセクションでは、行ごとの訳文・具体的なメモ・（日本語漢字の）ふりがなが既定で求められ、改稿後は最終歌詞に合わせた新しい訳文が必要です
- **訳文が省略されるとき**：歌詞と指示言語が同じ場合、同一言語の簡体・繁体や地域変種の場合、歌詞のない器楽セクション、または「歌詞のみ／翻訳不要」を明示した場合は既定の訳文を省略します（漢字やアルファベットを共有する別言語同士は省略対象外であり、同言語でも日本語の漢字ふりがなは引き続き確認します）
- 先に確認します。変更は Command+Z で取り消せます。モデルが誤ることはあります
- 曲全体の創作は「現在の形式に合わせる」が既定で、セクション ID ごとに照合して書き戻します（返信順が入れ替わっても別の段へ誤って上書きしません）。欠落・重複・不明 ID・誤欄・必須項目不足がある場合は元の稿を保持し、最大 1 回の修復でも通らないか中止・編集中に変化があれば対象セクションと項目を示して停止します
- **拡張時に元のセクションを残す方法**：1 段だけ直すときは段落 Imagine、曲全体では「現在の形式に合わせる」を保ちます。Harness（MCP）から拡張すれば、既存のセクション ID・旧稿・メモ・読みを変えずに前後に新セクションを追加できます
- 曲全体では空の曲名、言語、テンポ、調、拍子を補えます。曲名はタイトル欄へ書き、アイデアには書きません
- 段落Imagineの創作は曲全体を文風の参考として渡し、今のセクションだけを書き戻します
- 段落Imagineは曲全体や他のセクションを変えられません。止めて知らせ、書き込みません

モデル処理中は `Command-Esc` で中止できます。中止した返信は曲に入りません。

一つのセクションを処理している間は、そのセクションだけに薄い赤の覆いが掛かり、中の編集やその他の操作はできません。他のセクションはそのまま使えます。曲全体のときは、すべてのセクションに同じ薄い赤の覆いが掛かります。処理が終わるか、Command-Esc で中断すると覆いは消え、また操作できます。曲リストと設定は覆いません。

曲全体の処理中は曲情報、着想と設定、セクションの追加と並べ替えも無効になります。セクション単位の処理では他のセクションを編集でき、返信はそのタスクで許可された項目だけに反映します。
"""),
        Section(icon: "link", title: "Harness から曲ライブラリを使う（MCP）", bodyMarkdown: """
**1. MCP を有効にしてサンプル曲を共有**
「夜航灯」を作成し、歌詞を 2 セクション書きます。「設定 → MCP 接続管理」で MCP を有効にして、「MCP 接続ガイドを表示」でローカル IDE に合った形式をコピーし、貼り付けて再読み込みします。「共通の権限」で曲を選び、書き込みを許可します。

MCP stdio に対応するローカル IDE は接続できます。権限の変更はすべての接続に即時適用されます。IDE は API キー、モデルの接続先や認証情報を読み取り、書き出し、変更できません。

接続ガイドと作業手順を読む · `MCP_CONNECT.md` · `workflow_get`

**2. Codex で AI に 2 番目のセクションを書き直してもらう（ロック表示・中止・普段の編集）**
接続済みの **Codex CLI** で自然言語で依頼します。例えば「『夜航灯』の 2 番目のセクションを書き直し、1 番目とそれ以外の内容はそのまま残して」と伝えます。
- **ロック表示が出る理由**：Harness が書き込みを始めると、Simple Melody は確定可能なローカル入力を先に保存し（日本語入力の変換中や未完成の BPM 入力中は相手を待たせます）、影響するデータの暗号化バックアップを作成したうえで、すべてのウィンドウに「ライブラリの編集をロック中」の覆いを出し、接続元と保存待ち件数を表示します。手編集と AI の下書きが衝突するのを防ぎ、変更は下書きに一時保存されたあと、一連の作業の完了時にまとめて保存されます。
- **中止する方法**：処理中でも `Esc`、`⌘Esc`（`Command-Esc`）、またはカード上の「作業を取り消す」を押せば、未保存の下書きをすべて破棄してロックを解除でき、保存済みの曲は変わりません（約 2 分間応答がない場合や切断時も自動で取り消されます）。
- **Imagine の中止キーとの違い**：アプリ内蔵の **Imagine** は対象のセクションやエディタだけに薄い赤の覆いを掛け（曲リストと設定は操作可能）、中止ショートカットは `⌘Esc`（`Command-Esc`）です。`Esc` 単体では Imagine は止まりません。
- **読み取り専用と手動編集**：許可範囲内の曲やフォルダを読むだけの問い合わせではロック表示は出ず、作業を妨げません。Harness の書き込み中でなければ、普段どおり手動で歌詞を編集・並べ替え・取り消しでき、内容はローカルにとどまります。

**3. 曲ごとゴミ箱へ移す（追加権限と本体での確認）**
例えば **Codex CLI** で「『夜航灯』をゴミ箱へ移して」と依頼する場合です。
- **追加権限が必要**： 「書き込みと編集を許可」をオンにし、曲をごみ箱へ移動するたびにこの Mac で承認します。
- **本体で保存済みの曲名・フォルダ・曲 ID を確認**：Simple Melody に戻り、承認ダイアログの上部にある IDE が申告した名前、独立表示された「接続元が記入した理由」、そして「保存済みの曲」行に表示された正式な曲名・カード上のフォルダ経路・セクション数／着想数・固定の曲 ID を確認します（深い階層の経路は要約で省略される場合があるため、固定の曲 ID も併せて確認してください）。
- **同じ作業内で曲名やフォルダが変わったときの見分け方**：同じ作業ラウンド内で AI が先に「夜航灯」の下書きタイトルや移動先フォルダ、セクション数／着想数を変えていた場合、ダイアログでは最初に「保存済みの曲」の元の情報を示し、その下に「今回の下書き」として変更後の名前・経路・件数を並べて表示します。必ず元の曲を確認してから判断してください。
- **拒否と承認後の確定タイミング**：「拒否」を押す（または `Esc` / `⌘Esc`）と、その作業ラウンドの未保存変更ごと取り消され、曲は元のフォルダに残ります（約 2 分間未応答でも期限切れで取り消されます）。「ゴミ箱へ移動」を押しても、その時点では下書きに**一時反映**されるだけで、実際にゴミ箱へ移るのは Harness が作業を完了・確定したあとです。確定前に取り消し・期限切れ・切断が起きれば曲は移動しません。
- **通常の検索範囲**：AI の通常の曲一覧・検索は許可されたライブラリ内の曲だけを対象とし（タイトル・アーティスト・アルバム・タグで検索）、ゴミ箱や未許可のフォルダは除外されます。

**4. その他の削除承認・ゴミ箱の明示的読み取り・一般設定・本機保護**
- **歌詞セクションの削除**： 原則として毎回承認します。自動削除は最後のセクションも対象です。
- **読み（ふりがな）と着想の個別削除**：「読みの削除を申請」「着想の削除を申請」は常に本機での個別承認が必要です（「常に許可」はありません）。通常の「曲を編集」では読みの追加・その場での修正・一意に特定できる位置ズレの自動追従を行えますが、改稿を通じて削除承認を回避したり既存の読み ID を別の同名文字へ付け替えたりはできません。
- **通常フォルダの個別削除**：「指定フォルダ」または「ライブラリ全体」の範囲と「通常フォルダの削除を申請」が必要で、毎回本機での承認が必要です（システムのゴミ箱と配下は削除不可）。**フォルダ解散**（対象フォルダを消し、直下のサブフォルダと曲を親フォルダまたはルートへ移動）と**フォルダを削除して内容をゴミ箱へ移動**（配下全体を削除し中の全曲をゴミ箱へ移動。曲が含まれる場合は「ゴミ箱への移動を申請」も必要）の 2 方式があり、確認カードで経路・移動先・影響一覧を事前に確認できます。
- **ゴミ箱の明示的読み取り専用**：「ゴミ箱の読み取り専用アクセス」を別途オンにすると、ゴミ箱の閲覧を明示的に指示したときだけゴミ箱とサブフォルダ内の曲を読み取れます（ライブラリ内の曲とは独立して許可でき、書き込みや復元、作業下書きとの混用はできません）。
- **一般設定の変更申請**：「一般設定の変更申請を許可」をオンにすると、曲の書き込み作業とは別に**テーマ**・**文字サイズ**・**表示言語**を 1 項目ずつ申請できます（単独許可も可能）。毎回、変更前後の値を示す本機確認カードで「この変更を適用」を押したときだけ反映されます。
- **連続申請の頻度制限と最近のアクティビティ**： 申請が集中すると一時的に制限され、接続や操作の概要は最大 50 件保存されます。

**5. 一連の変更をまとめて戻す・競合が起きたとき**
変更が確定したあと、元に戻す方法は 2 つあります。1 つ目は、変更を確定した**元のブリッジセッション**（例えば Codex）に「さっきの変更をまとめて戻して」と依頼する方法（同じブリッジセッションから申請でき、Simple Melody で最終確認が出ます）。2 つ目は、Simple Melody で `⌘Z`（`Command+Z`）を押すか、メニューの「編集 → Harness の一連の変更を戻す」を選び、対象曲・フォルダ経路・固定の曲 ID を確認して「まとめて戻す」を押す方法です（「キャンセル」を押せば現状を保ち、戻すための記録も残ります）。
- **あとから手動で 1 行書いた場合**：AI が「夜航灯」の 2 番目を直したあとで、自分で歌詞を 1 行書き足した（またはタイトル・調・アーティスト等を編集した）とします。1 回目の `⌘Z` は手編集を先に取り消し、もう 1 回 `⌘Z` を押したときに Harness のまとめて戻す確認が開きます。
- **Imagine が動いている場合**：内蔵の Imagine と一連の変更の戻しは同時実行できません。Imagine の実行中は外部からの戻し申請がビジー扱いになり、本体の `⌘Z` やメニューからも実行されません（確認ダイアログを開いたあとで Imagine が始まった場合、実行を押すと Imagine の完了またはキャンセル後に再試行するよう案内されます）。記録は残るため Imagine の終了後や `⌘Esc` で中止したあとに再試行できますが、Imagine がそのラウンドの対象曲に新しい結果を書き込んだ場合は後から戻すと競合になります。
- **対象がすでに変わっている場合**：対象曲がその後さらに編集・移動されたり、元のフォルダでの配置や隣接曲の順序が変わっていたりすると、「変更を戻せませんでした」（一部の曲が変更されたため、今回の変更は維持されます。）と表示され、新しい編集を上書きせずに現状を保ちます。
- **作業ごとのバックアップは閲覧不可**：アプリは直近最大 10 回分の書き込みについて非公開の暗号化履歴を自動保存しますが、**ファイルとして閲覧することはできません**。閲覧や長期保管できるコピーが必要なときは「設定 → データ → 楽曲ライブラリを一括バックアップ」を使ってください。
- **競合が出たときの対処**：そのまま**現在のライブラリを保ち**、変わった箇所を確認して（必要なら先に一括バックアップを取り）手動で整えてください。**モデルに記憶から古い稿を書き直させない**よう注意してください。元の言い回しやふりがな、メタ情報がずれる原因になります。
"""),
        Section(icon: "music.note.list", title: "歌詞プレビュー", bodyMarkdown: """
ツールバーの歌詞プレビューアイコンで開きます（アイデア・設定と排他）。

プレビュー：
- 上部に楽曲タイトル + アーティスト
- セクションリスト（スクロールスパイ風ハイライト）
- アクティブセクションはアクセント色 + 大きめのフォント

**セクション下の小字**（設定で切替）:
- **メモ**: 歌詞ブロックの下に灰色のメモを 1 本
- **訳文**: 各歌詞行の下に同じ番号の灰色の訳。空行は位置を保ち、余った訳行も残します

**インタラクション**:
- エディタでセクションをクリック → プレビューはその段を曲情報の下の区切り線に揃え、ハイライトします
- プレビューでダブルクリック → エディタも同じ区切り線に揃え、フラッシュしてカーソルを置きます
"""),
        Section(icon: "square.and.arrow.up", title: "インポート / エクスポート", bodyMarkdown: """
**エクスポート**: ツールバーのエクスポート
- 「テキストとして書き出す（すべての情報）」→ 完全な `.smelody.txt`（メタ情報、歌詞、ふりがな、訳、メモ、着想）
- 「内容を選んでエクスポート」：歌詞本文・訳・ふりがな・メモ・着想・セクションの拍数をチェックしてから書き出します。セクションの拍数を選ぶと `Beats:` を書きます。外すとこの行は出さず、曲の拍子 `Beat:` は残ります。セクションの拍数だけでも書き出せます。ふりがなだけを選んでも歌詞本文は付きます。外した欄は空のまま入り、捏造しません
- 新ファイルはバージョン付きテキスト形式で、読みの位置を `Annotations:` に保存します。旧形式の `Ruby:` も読み込めます
- フォルダ / 複数選択 → 一括エクスポート（すべての情報）

**インポート**: ツールバーのインポート
- `.smelody.txt` 対応
- 複数選択インポート、楽曲はルートに配置

**バックアップ**:
- 複数選択 → 右クリック → 「バッチバックアップ」
- 設定からライブラリ全体（フォルダ構造込み）もバックアップできます
"""),
        Section(icon: "gearshape", title: "設定", bodyMarkdown: """
ツールバーの歯車をクリックすると、設定は**右カラム**で開きます。閉じるボタンはありません。もう一度押すか、アイデア / プレビューに切り替えます。

**テーマ**: システムに追従 / ライト / ダーク

**フォントサイズ**: スライダーは文字の大きさだけを変え、ウィンドウと欄の幅はそのままです

**言語**: リストで選び、「システムに合わせる」も選べます。簡体中文 / 繁体中文 / English / 日本語 / 한국어 / Español

**LLM**: プロバイダ URL、モデル名（空可）、API キー。保存してから接続を試せます

**MCP 接続管理**: ローカルサービスの有効化、共通の権限、公開ガイド、操作の承認、IDE 接続を管理します。

**データ**: 削除前の確認、ライブラリの一括バックアップ

**スキル錬成**: 作詞 / 作曲の Skill を、ファイルを扱えるモデルへ書き出します

**ヘルプ**: 変更履歴、この使用ガイド

**ダウンロード**: 二次メニューで更新を確認。起動時は静かに調べ、新しい版があるときだけ知らせます
"""),
        Section(icon: "arrow.counterclockwise", title: "完全バックアップと復元", bodyMarkdown: """
設定のバックアップでは、フォルダ、ゴミ箱、順序、日時、読みを含む全ライブラリを保存します。バックアップ内の `library.smelody-backup.json` を選び、復元を確認すると現在のライブラリを置き換えます。置き換える前に旧ライブラリの完全なコピーを保存し、完了後に場所を表示します。旧 `.smelody.txt` は引き続きインポートから新しい作品として読み込み、元の ID やフォルダ構造は復元しません。新テキスト形式は空行と複数行の着想を保持します。API Key はシステムのキーチェーンに保存し、移行失敗時は旧値を残して再試行できます。

Harness（MCP）の書き込み時に自動作成される暗号化バックアップは、一連の作業の取り消し・復元専用で**閲覧できません**。手動の一括バックアップの代わりにはならず、完全バックアップから復元するとそれ以前の Harness の復元履歴と進行中の接続は無効になります。
"""),

    ]

    // MARK: 韩语

    private static let koSections: [Section] = [
        Section(icon: "wand.and.stars", title: "빠른 시작", bodyMarkdown: """
Simple Melody는 macOS 네이티브 가사 작성 앱입니다. 열면 메인 창이 화면을 채웁니다(메뉴 바와 Dock은 그대로). 나중에 크기를 바꿀 수 있습니다.

**기본 흐름**:
1. 도구 막대에서 `+ 새 곡`을 누르거나 왼쪽에서 우클릭
2. 가운데에 섹션(Verse / Chorus / Bridge / ...)을 추가
3. 가사를 쓰고, 발음을 달거나 번역을 엽니다
4. 오른쪽 「아이디어」에 창작 배경을 적습니다
5. 끝나면 「내보내기」로 `.smelody.txt`를 만듭니다

**단축키**:
- `⌘N` 새 곡
- `⇧⌘N` 새 섹션
- `⌘D` 선택한 곡을 휴지통으로
- `⌘W` 현재 창 닫기
- `Command (⌘)` 키를 누른 채 섹션의 − 또는 + 버튼을 클릭하면 한 박씩 조절됩니다
- `Command-Esc`(`⌘Esc`) 진행 중인 Imagine 취소
- `Esc` 또는 `⌘Esc` 진행 중인 Harness(MCP) 쓰기 작업 취소
- `Command+Z`(`⌘Z`) 직접 고친 내용을 먼저 되돌리고, 그보다 최신 수동 편집이 없으면 최근 Harness 작업 전체를 되돌리는 확인 창을 엽니다(메뉴의 「편집 → Harness 작업 되돌리기」도 가능)
"""),
        Section(icon: "rectangle.stack.fill", title: "세 칸 레이아웃", bodyMarkdown: """
**왼쪽(곡 목록)**:
- 모든 곡 / 폴더 / 휴지통
- 클릭으로 전환, 우클릭으로 메뉴
- ⌘/⇧ 클릭으로 여러 개 선택한 뒤 우클릭
- 끌어다 순서 바꾸기

**가운데(편집)**:
- 곡 정보(제목 / 아티스트 / 언어 / BPM / 조성 / 박자)
- 섹션 목록
- 가사 편집. 후리가나가 있으면 한자 위에 나옵니다
- 내보내기 왼쪽이 곡 전체 Imagine

**오른쪽(아이디어 / 가사 미리보기 / 설정)**:
- 세 가지는 동시에 열리지 않습니다
- 아이디어: 창작 배경
- 가사 미리보기: 음악 앱처럼 가사 전체
- 설정을 열면 오른쪽이 넓어지고, 나가면 돌아갑니다
"""),
        Section(icon: "folder.fill", title: "폴더와 휴지통", bodyMarkdown: """
**폴더 만들기**: 왼쪽에서 우클릭 → 새 폴더

**조작**:
- 곡을 폴더 제목 줄에 끌어다 놓기
- 곡 우클릭 → 위로 / 아래로 (목록 안, 폴더를 넘지 않음)
- 폴더 안 곡 우클릭 → 다른 폴더로 / 일괄 이동
- 폴더 우클릭 → 위로 / 아래로 (폴더 사이; 미분류 곡은 항상 폴더 위)
- 폴더 우클릭 → 폴더로 합치기, 해체, 삭제, 내보내기

**휴지통**:
- 사이드바 맨 아래(빨간 아이콘)
- 복원 또는 영구 삭제
- 영구 삭제는 두 번 확인합니다(되돌릴 수 없음)

**여러 선택**: ⌘/⇧ 클릭 후 우클릭
"""),
        Section(icon: "character.bubble.fill", title: "가사 편집", bodyMarkdown: """
**섹션 종류**: Intro / Verse / Chorus / Bridge / Outro / 사용자 지정. 색, 태그, 아이콘이 다릅니다.

**발음**: 가나가 한자 위에 올라갑니다. 가사 글자는 그대로입니다.
- 한자를 누르면 가사를 고치고, 위의 가나를 누르면 읽기를 고칩니다
- 주석이 없는 글자 위에는 가나가 없습니다
- 읽기의 정확한 위치, 언어와 생성 출처를 보존하므로 같은 한자가 반복되어도 정확히 가져옵니다
- 각 섹션의 박자 수는 `Beats:` 줄입니다. 가져오기와 내보내기에 남습니다. 이 줄이 없는 옛 파일도 가져올 수 있습니다

**섹션 박자 수**  `Command (⌘)` 키를 누른 채 섹션의 − 또는 + 버튼을 클릭하면 한 박씩 바뀝니다. 키를 놓고 클릭하면 앞뒤 마디 경계에 맞춰집니다. 4/4박자에서 8박일 때 ⌘ 키를 누른 채 −를 클릭하면 7박입니다. 7박에서 키를 놓고 −를 클릭하면 4박, +를 클릭하면 8박이 됩니다.

**메트로놈**  곡 정보를 펼치고 박자표나 BPM을 클릭하세요. 숫자를 클릭해 속도를 입력하거나 멜로디에 맞춰 ‘탭 템포’를 여러 번 누르세요. 각 박을 클릭하면 강박, 약박, 무음으로 전환됩니다. 박자표, 세분화, 음색, 음량, 트랙패드 피드백을 조절해 보세요. 박자표를 다시 눌러 창을 닫아도 재생은 계속됩니다. ‘곡에 저장’을 눌러야 속도와 박자표가 곡에 반영됩니다.

**메모와 번역**: 섹션에서 메모 또는 번역을 엽니다. 동시에 열 수 없습니다. Command를 누른 채 메모, 번역, 접기를 누르면 곡 전체가 같이 열리거나 닫힙니다.

**접기 / 펼치기**: 섹션 머리의 화살표. 두 번 클릭도 됩니다.

**섹션으로 이동**: 편집에서 고르거나 미리보기에서 두 번 클릭하면, 그 섹션은 곡 정보 아래 구분선에 맞춥니다.

**순서 바꾸기**: 왼쪽 버튼을 길게 누른 뒤 끕니다. 위쪽에 놓으면 앞, 아래쪽에 놓으면 뒤입니다. 목록 위쪽에서는 자동으로 위로 스크롤됩니다. 가사 칸에 섹션 번호가 들어가지 않습니다.

**Imagine과 삭제**: 오른쪽 버튼을 길게 누른 뒤 끕니다(트랙패드는 두 손가락 드래그, 누르지 않아도 됨). 오른쪽으로 끌면 왼쪽의 파란 Imagine, 왼쪽으로 끌면 오른쪽의 빨간 삭제가 나옵니다. 드래그하지 않는 우클릭은 그대로 섹션 메뉴입니다.

**편집기 높이**는 내용에 맞춰 늘어납니다. 커서가 안에 있어도 휠로 바깥 페이지를 굴릴 수 있습니다.
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
먼저 설정에 공급자 주소와 API 키를 넣습니다. 모델 이름은 비워 둘 수 있습니다. 매개변수가 큰 모델을 권합니다.

**시작 위치**:
- **Imagine**(내보내기 왼쪽): 곡 전체
- **단락 Imagine**(오른쪽 버튼을 길게 눌러 오른쪽으로 끌기, 왼쪽 파란 버튼. 트랙패드는 두 손가락 드래그, 누르지 않아도 됨): 그 섹션만

**번역**, **창작**, **후리가나**를 고릅니다.

**번역**:
- 목표 언어를 고르면 다음에도 기억합니다
- 추가 요청은 선택. 프롬프트는 비워도 됩니다
- 가사가 없는 섹션은 건너뛰고, 메모를 가사로 쓰지 않습니다
- Translation 칸만 받아 번역에 쓰며 메모를 번역으로 저장하지 않습니다(가사와 메모도 유지됩니다)

**창작**:
- 곡에 있는 내용으로 다시 씁니다. 다른 언어로 가사를 새로 쓰거나 고친 구간은 기본적으로 줄별 번역, 실용적인 메모, (일본어 한자) 후리가나를 함께 요구하며 가사를 바꾸면 최종 가사에 맞는 새 번역을 다시 제출해야 합니다
- **번역이 생략되는 경우**: 가사와 지시 언어가 같거나 같은 언어의 간체·번체/지역 변종인 경우, 가사가 없는 기악 구간, 또는 「가사만/번역 없이」를 명시한 경우에만 기본 번역을 생략합니다(한자나 알파벳을 공유하는 다른 언어끼리는 생략하지 않으며, 같은 언어라도 일본어 한자 후리가나는 계속 확인합니다)
- 먼저 확인합니다. 바꾼 내용은 Command+Z로 되돌릴 수 있습니다. 모델이 틀릴 수는 있습니다
- 곡 전체 창작은 「현재 형식을 따름」이 기본이며 섹션 ID 기준으로 정확히 반영합니다(응답 순서가 바뀌어도 다른 구간에 덮어쓰지 않습니다). 누락·중복·알 수 없는 ID·잘못된 칸·필수 항목 부족이 있으면 원본을 유지하고 최대 1회 보완 후에도 통과하지 못하거나 취소·변경되면 해당 섹션과 항목을 알리고 멈춥니다
- **확장할 때 기존 섹션을 보존하는 방법**: 한 구간만 고칠 때는 단락 Imagine을, 곡 전체를 다듬을 때는 「현재 형식을 따름」을 유지하세요. Harness(MCP)로 확장하면 기존 섹션 ID·원문·메모·발음을 건드리지 않고 앞뒤에 새 섹션을 추가할 수 있습니다
- 빈 제목, 언어, 빠르기, 조성, 박자를 채울 수 있습니다. 제목은 제목 칸에 쓰고 아이디어에는 쓰지 않습니다
- 단락 Imagine 창작은 문체를 맞추려고 곡 전체를 보내고, 지금 섹션만 다시 씁니다
- 단락 Imagine은 곡 전체나 다른 섹션을 바꾸지 못합니다. 멈추고 알리며 쓰지 않습니다

모델이 일하는 동안 `Command-Esc`로 취소합니다. 취소한 답은 곡에 들어가지 않습니다.

한 섹션을 처리하는 동안에는 그 섹션만 옅은 붉은 가림이 덮고, 안의 편집과 다른 조작은 멈춥니다. 다른 섹션은 그대로 쓸 수 있습니다. 곡 전체를 처리할 때는 모든 섹션에 같은 옅은 붉은 가림이 덮입니다. 끝나거나 Command-Esc로 중단하면 가림이 사라지고 다시 조작할 수 있습니다. 곡 목록과 설정은 가리지 않습니다.

곡 전체를 처리할 때는 곡 정보, 영감과 설정, 섹션 추가와 순서 변경도 잠깁니다. 섹션 작업 중에는 다른 섹션을 편집할 수 있으며 응답은 해당 작업에 허용된 항목만 갱신합니다.
"""),
        Section(icon: "link", title: "Harness로 곡 라이브러리 다루기(MCP)", bodyMarkdown: """
**1. MCP를 켜고 예시 곡 공유**
가사 섹션이 두 개인 「밤항등」을 만듭니다. 「설정 → MCP 연결 관리」에서 MCP를 켜고 MCP 연결 안내에서 로컬 IDE에 맞는 형식의 구성을 복사해 붙여 넣고 다시 불러옵니다. 통합 권한에서 곡을 고르고 쓰기를 허용합니다.

MCP stdio를 지원하는 모든 로컬 IDE를 연결할 수 있습니다. 권한 변경은 모든 연결에 즉시 적용됩니다. IDE는 API 키, 모델 엔드포인트 또는 자격 증명을 읽거나 내보내거나 변경할 수 없습니다.

연결 안내와 작업 절차 보기 · `MCP_CONNECT.md` · `workflow_get`

**2. Codex에서 AI에게 두 번째 섹션 수정 요청하기(잠금 가림·취소·평소 편집)**
연결된 **Codex CLI**에서 자연어로 요청합니다. 예를 들어 "「밤항등」의 두 번째 섹션만 새로 써 주고 첫 번째 섹션과 나머지 내용은 그대로 두어 줘."라고 입력합니다.
- **잠금 가림이 뜨는 이유**: Harness가 쓰기 작업을 시작하면 Simple Melody는 확정할 수 있는 로컬 입력을 먼저 저장하고(한글 조합 중이거나 미완성 BPM을 입력 중이면 상대에게 잠시 기다리도록 알립니다), 영향받는 데이터의 암호화 백업을 만든 뒤 모든 창에 「라이브러리 편집 잠김」 가림과 출처·대기 건수를 표시합니다. 직접 편집과 AI 초안이 부딪히는 것을 막기 위함이며, 모든 변경은 임시 저장되었다가 작업이 끝날 때 한꺼번에 저장됩니다.
- **취소하는 방법**: 작업 중 언제든 `Esc`, `⌘Esc`(`Command-Esc`)를 누르거나 카드의 「작업 취소」를 누르면 미저장 초안을 모두 버리고 잠금을 풀며 저장된 라이브러리는 그대로 남습니다(약 2분간 응답이 없거나 연결이 끊겨도 자동 취소됩니다).
- **Imagine의 취소 키는 다릅니다**: 앱 내장 **Imagine**은 해당 섹션이나 편집 영역에만 옅은 붉은 가림을 띄우고(곡 목록과 설정은 계속 사용 가능) `⌘Esc`(`Command-Esc`)로 취소합니다. `Esc`만 눌러서는 Imagine이 취소되지 않습니다.
- **읽기 전용과 직접 편집**: 허용 범위의 곡이나 폴더를 읽기만 할 때는 잠금 가림이 나타나지 않으며 작업을 방해하지 않습니다. Harness 쓰기 작업이 진행 중이 아닐 때는 평소처럼 가사를 직접 쓰고 순서를 바꾸고 되돌릴 수 있으며 변경은 로컬에 남습니다.

**3. 곡 전체를 휴지통으로 옮기기(추가 권한과 앱 내 확인)**
예를 들어 **Codex CLI**에서 "「밤항등」을 휴지통으로 옮겨 줘."라고 요청하는 경우입니다.
- **추가 권한 필요**: 「쓰기 및 편집 허용」을 켜고 곡을 휴지통으로 이동할 때마다 이 Mac에서 승인합니다.
- **앱에서 정식 곡 제목·폴더·곡 ID 확인**: Simple Melody로 돌아와 승인 창 맨 위의 IDE가 제공한 이름, 따로 표시되는 「출처에서 작성한 이유」, 그리고 「저장된 라이브러리」 줄의 정식 곡 제목·카드에 표시된 폴더 경로·구간 및 영감 수·고정 곡 ID를 확인합니다(깊은 폴더 경로는 요약에서 줄여질 수 있으므로 고정 곡 ID도 함께 확인하세요).
- **같은 작업에서 이름이나 폴더를 바꿨을 때 볼 곳**: 같은 작업 안에서 AI가 먼저 「밤항등」의 초안 제목이나 폴더, 구간·영감 수를 바꿨다면, 확인 창은 먼저 「저장된 라이브러리」의 원래 곡 정보를 보여 주고 바로 아래에 「이번 작업의 초안」 줄로 바뀐 제목·경로·개수를 따로 표시합니다. 원래 곡을 먼저 확인한 뒤 결정하세요.
- **거부와 승인 후 저장 완료 대기**: 「거부」를 누르거나 `Esc` / `⌘Esc`를 누르면 해당 작업의 미저장 변경 전체가 취소되고 곡은 원래 폴더에 남습니다(약 2분 동안 응답하지 않아도 만료되어 취소됩니다). 「휴지통으로 이동」을 눌러도 그 시점에는 작업 초안에 **임시 반영**될 뿐이며, 실제로 휴지통으로 옮겨지려면 Harness가 작업을 성공적으로 마무리해 저장해야 합니다. 저장 전에 취소·만료·연결 해제가 일어나면 곡은 이동하지 않습니다.
- **일반 검색 범위**: AI의 일반 목록 조회와 검색은 허용된 라이브러리 안의 곡만 다루며(제목·아티스트·앨범·태그 기준), 휴지통과 미허용 폴더는 기본적으로 건너뜁니다.

**4. 추가 삭제 승인·명시적 휴지통 읽기·일반 설정·로컬 보호 장치**
- **가사 구간 삭제**: 기본적으로 매번 승인합니다. 자동 삭제는 마지막 섹션에도 적용됩니다.
- **발음 주석과 영감 개별 삭제**: 「발음 삭제 요청」과 「영감 삭제 요청」은 매번 이 Mac에서 직접 승인해야 합니다(항상 승인 불가). 일반 「곡 편집」에서는 발음 추가, 제자리 읽기 수정, 원래 위치가 유일하게 확인되는 안전한 이동은 허용되지만, 가사 수정을 통해 삭제 승인을 우회하거나 기존 발음 ID를 다른 동일 글자로 옮겨 묶을 수 없습니다.
- **일반 폴더 개별 삭제**: 「지정 폴더」 또는 「전체 라이브러리」 범위와 「일반 폴더 삭제 요청」이 필요하며 매번 로컬 승인이 필요합니다(시스템 휴지통과 하위 폴더는 삭제 불가). **폴더 해제**(해당 폴더를 지우고 직속 하위 폴더와 곡을 상위 폴더 또는 루트로 이동)와 **폴더 삭제 및 내용 휴지통 이동**(전체 하위 트리를 삭제하고 안의 모든 곡을 휴지통으로 이동, 곡이 있으면 「휴지통 이동 요청」도 필요) 두 방식을 지원하며, 확인 창에서 대상 경로·이동 대상·영향 목록을 모두 확인할 수 있습니다.
- **명시적 휴지통 읽기 전용**: 「휴지통 읽기 전용 접근」을 별도로 켜면 사용자가 휴지통 조회를 명시할 때만 휴지통과 하위 폴더의 곡을 읽기 전용으로 볼 수 있습니다(라이브러리 곡 권한과 독립 부여 가능, 쓰기·복원 및 작업 초안 혼용 불가).
- **일반 설정 변경 요청**: 「일반 설정 변경 요청 허용」을 켜면 곡 쓰기 작업 밖에서 **테마**, **글자 크기**, **표시 언어** 변경을 항목별로 요청할 수 있습니다(단독 허용 가능). 매번 변경 전후 값을 보여 주는 로컬 확인 창에서 「이 변경 적용」을 눌러야 반영됩니다.
- **반복 요청 제한과 최근 활동**: 요청이 몰리면 일시적으로 제한됩니다. 최근 연결과 작업 요약을 최대 50건 보관합니다.

**5. 작업 전체 되돌리기와 충돌 대처**
변경이 저장된 뒤 되돌리는 방법은 두 가지입니다. 첫째, 작업을 저장한 **원래 출처**(예: Codex)에 "방금 작업 전체를 되돌려 줘."라고 요청하면(그 작업을 저장한 출처만 요청 가능) Simple Melody에 최종 확인 창이 뜹니다. 둘째, Simple Melody에서 `⌘Z`(`Command+Z`)를 누르거나 메뉴의 「편집 → Harness 작업 되돌리기」를 선택해 대상 곡·폴더 경로·고정 곡 ID를 확인한 뒤 「전체 변경 되돌리기」를 누릅니다(「취소」를 누르면 현재 상태를 유지하며 되돌리기 기록도 그대로 남습니다).
- **나중에 직접 한 줄 더 입력한 경우**: AI가 「밤항등」 두 번째 섹션을 고친 뒤 사용자가 가사를 한 줄 더 적었거나 제목·조성·아티스트 등을 고쳤다면, 첫 번째 `⌘Z`는 방금 직접 입력한 내용을 먼저 되돌리고, `⌘Z`를 한 번 더 눌러야 Harness 작업 전체 되돌리기 확인 창이 뜹니다.
- **Imagine이 작업 중인 경우**: 내장 Imagine과 작업 전체 되돌리기는 함께 실행되지 않습니다. Imagine이 도는 동안 외부 되돌리기 요청은 사용 중 상태로 거절되고, 앱의 `⌘Z`나 메뉴도 되돌리기를 실행하지 않습니다(확인 창이 열린 뒤 Imagine이 시작된 상태에서 확인을 누르면 Imagine이 끝나거나 취소된 뒤 다시 시도하라고 안내합니다). 되돌리기 기록은 남아 있으므로 Imagine이 끝나거나 `⌘Esc`로 취소한 뒤 다시 시도할 수 있지만, Imagine이 그 작업에 포함됐던 곡에 새 결과를 저장했다면 이후 되돌리기는 충돌로 멈춥니다.
- **대상이 이미 바뀐 경우**: 해당 작업이 건드린 곡이 이후 다시 편집·이동되었거나 원래 폴더의 자리·이웃 곡 순서가 달라졌다면 「작업을 되돌릴 수 없음」(일부 곡이 변경되어 이번 작업을 유지합니다.) 안내가 뜨며 새 편집을 덮어쓰지 않고 현재 상태를 유지합니다.
- **작업별 백업은 열어 볼 수 없음**: 앱은 최근 최대 10회 쓰기 작업의 비공개 암호화 되돌리기 기록을 자동 보관하지만 **파일처럼 둘러볼 수는 없습니다**. 보관용으로 열람 가능한 사본이 필요하면 「설정 → 데이터 → 라이브러리 한 번에 백업」을 사용하세요.
- **되돌리기 충돌이 났을 때**: **현재 라이브러리 상태를 그대로 유지**하고 바뀐 부분을 확인한 뒤(필요하면 먼저 전체 백업을 만든 다음) 직접 수정하세요. **모델에게 기억에 의존해 옛 초안을 다시 쓰라고 시키지 마세요**. 원래 표현이나 발음 주석, 곡 정보가 어긋날 수 있습니다.
"""),
        Section(icon: "music.note.list", title: "가사 미리보기", bodyMarkdown: """
도구 막대에서 가사 미리보기 아이콘을 누릅니다(아이디어·설정과 함께 열리지 않음).

미리보기:
- 위에 제목 + 아티스트
- 섹션 목록과 스크롤 하이라이트
- 활성 섹션은 강조색과 조금 큰 글자

**섹션 아래 작은 글** (설정에서 고름):
- **메모**: 가사 덩어리 아래에 회색 메모 한 줄
- **번역**: 각 가사 줄 아래에 같은 번호의 회색 번역. 빈 줄은 자리를 지키고, 남는 번역 줄도 남습니다

**상호작용**:
- 편집에서 섹션을 클릭 → 미리보기는 그 섹션을 곡 정보 아래 구분선에 맞추고 강조합니다
- 미리보기에서 두 번 클릭 → 편집도 같은 구분선에 맞추고, 깜빡인 뒤 커서를 둡니다
"""),
        Section(icon: "square.and.arrow.up", title: "가져오기 / 내보내기", bodyMarkdown: """
**내보내기**: 도구 막대의 내보내기
- 「텍스트로 내보내기(모든 정보)」→ 완전한 `.smelody.txt` (정보, 가사, 후리가나, 번역, 메모, 영감)
- 「내용 골라 내보내기」: 가사 본문, 번역, 후리가나, 메모, 영감, 섹션 박자 수를 고른 뒤 내보냅니다. 섹션 박자 수를 고르면 `Beats:`를 씁니다. 빼면 그 줄은 쓰지 않고, 곡의 박자 `Beat:`는 남습니다. 섹션 박자 수만 골라도 내보낼 수 있습니다. 후리가나만 골라도 가사 본문은 따라갑니다. 빼 둔 칸은 비어 들어오며 지어내지 않습니다
- 새 파일은 버전이 있는 텍스트 형식이며 `Annotations:`에 읽기 위치를 저장합니다. 이전 `Ruby:` 블록도 가져올 수 있습니다
- 폴더 / 여러 곡 → 일괄 내보내기(모든 정보)

**가져오기**: 도구 막대의 가져오기
- `.smelody.txt` 지원
- 여러 개 가져오면 기본적으로 루트에 둡니다

**백업**:
- 여러 곡 우클릭 → 일괄 백업
- 설정에서 폴더 구조까지 라이브러리 전체를 백업할 수 있습니다
"""),
        Section(icon: "gearshape", title: "설정", bodyMarkdown: """
도구 막대 톱니를 누르면 설정이 **오른쪽 열**에서 열립니다. 닫기 버튼은 없습니다. 다시 누르거나 아이디어 / 미리보기로 나갑니다.

**테마**: 시스템 따름 / 밝게 / 어둡게

**글자 크기**: 슬라이더는 글자만 바꿉니다. 창과 칸 너비는 그대로입니다

**언어**: 목록에서 고르고 「시스템을 따름」도 있습니다. 简体中文 / 繁體中文 / English / 日本語 / 한국어 / Español

**LLM**: 공급자 주소, 모델 이름(비워도 됨), API 키. 저장한 뒤 연결을 시험합니다

**MCP 연결 관리**: 로컬 MCP, 통합 권한, 공개 안내, 작업 승인 및 IDE 연결을 관리합니다.

**데이터**: 지우기 전 확인, 라이브러리 한 번에 백업

**스킬 연마**: 작사 / 작곡 스킬을 파일을 다룰 수 있는 모델로 내보냅니다

**도움말**: 변경 기록, 이 사용 가이드

**다운로드**: 2단 메뉴에서 업데이트를 확인합니다. 시작할 때는 조용히 확인하고, 새 버전이 있을 때만 알립니다
"""),
        Section(icon: "arrow.counterclockwise", title: "전체 백업과 복원", bodyMarkdown: """
설정의 백업은 폴더, 휴지통, 순서, 날짜와 읽기를 포함한 전체 라이브러리를 저장합니다. 백업 폴더의 `library.smelody-backup.json`을 선택하고 복원을 확인하면 현재 라이브러리를 바꿉니다. 먼저 이전 라이브러리의 전체 사본을 저장하고 완료 후 위치를 보여 줍니다. 이전 `.smelody.txt`는 가져오기로 새 작품을 만들며 원래 ID나 전체 폴더 구조를 복원하지 않습니다. 새 텍스트 형식은 빈 줄과 여러 줄 영감을 보존합니다. API Key는 시스템 키체인에 저장하며 이전 설정 이전에 실패하면 원래 값을 유지하고 다시 시도할 수 있습니다.

Harness(MCP) 쓰기 작업 때 자동으로 만드는 암호화 백업은 작업 취소와 전체 되돌리기 전용으로 **둘러볼 수 없으며** 수동 전체 백업을 대신하지 않습니다. 전체 백업을 복원하면 이전 Harness 되돌리기 기록과 활성 MCP 연결은 종료됩니다.
"""),

    ]

    // MARK: 西班牙语

    private static let esSections: [Section] = [
        Section(icon: "wand.and.stars", title: "Inicio rápido", bodyMarkdown: """
Simple Melody es una app nativa de macOS para escribir letras. Al abrirla, la ventana principal llena la pantalla (la barra de menú y el Dock se quedan). Luego se puede cambiar el tamaño.

**Flujo básico**:
1. Pulsa `+ Nueva canción` en la barra (o clic derecho a la izquierda)
2. Añade secciones (Verse / Chorus / Bridge / ...) en el centro
3. Escribe la letra; puedes añadir pronunciación o abrir la traducción
4. Usa Ideas a la derecha para el fondo creativo
5. Exporta a `.smelody.txt` al terminar

**Atajos**:
- `⌘N` nueva canción
- `⇧⌘N` nueva sección
- `⌘D` enviar las canciones elegidas a la Papelera
- `⌘W` cerrar la ventana actual
- Mantén pulsada la tecla `Command (⌘)` y haz clic en − o + en la sección para quitar o añadir un pulso
- `Command-Esc` (`⌘Esc`) cancelar un Imagine en curso
- `Esc` o `⌘Esc` cancelar una ronda de escritura activa de Harness (MCP)
- `Command+Z` (`⌘Z`) deshace primero los cambios manuales; si no hay cambios manuales más recientes, abre la confirmación local para revertir la última ronda de Harness (también en Edición → Revertir cambios de Harness)
"""),
        Section(icon: "rectangle.stack.fill", title: "Tres columnas", bodyMarkdown: """
**Izquierda (canciones)**:
- Todas las canciones / carpetas / Papelera
- Clic para cambiar; clic derecho para acciones
- Selección múltiple con ⌘/⇧ y luego clic derecho
- Arrastra para reordenar

**Centro (editor)**:
- Datos de la canción (título / artista / idioma / BPM / tonalidad / compás)
- Lista de secciones
- Editor de letra; el furigana sale encima de los kanji si hay lecturas
- Imagine de toda la canción está a la izquierda de Exportar

**Derecha (Ideas / vista previa / Ajustes)**:
- Las tres entradas son excluyentes
- Ideas: fondo creativo
- Vista previa: la letra completa, como en una app de música
- Al abrir Ajustes la columna se ensancha; al salir vuelve
"""),
        Section(icon: "folder.fill", title: "Carpetas y Papelera", bodyMarkdown: """
**Crear carpeta**: clic derecho a la izquierda → Nueva carpeta

**Operaciones**:
- Arrastra canciones al encabezado de una carpeta
- Clic derecho en la canción → Subir / Bajar (dentro de la lista)
- Clic derecho en una canción de carpeta → Mover a otra / Mover en lote
- Clic derecho en la carpeta → Subir / Bajar, reunir, disolver, borrar, exportar

**Papelera**:
- Siempre abajo del todo (icono rojo)
- Restaurar o borrar para siempre
- El borrado definitivo pide confirmación doble (irreversible)

**Selección múltiple**: ⌘/⇧ clic y luego clic derecho
"""),
        Section(icon: "character.bubble.fill", title: "Edición de la letra", bodyMarkdown: """
**Tipos de sección**: Intro / Verse / Chorus / Bridge / Outro / personalizado. Cada tipo tiene color, etiqueta e icono.

**Pronunciación**: el kana sale encima del kanji; la letra sigue en texto simple.
- Pulse el kanji para editar la letra; pulse el kana de encima para editar la lectura
- Los caracteres sin lectura no muestran furigana
- La exportación conserva la posición exacta, el idioma y el origen de cada lectura, incluso con caracteres repetidos
- Los pulsos de cada sección van en una línea `Beats:`. Importar y exportar los conservan. Los archivos viejos sin esa línea siguen importándose

**Pulsos de la sección**  Mantén pulsada la tecla `Command (⌘)` y haz clic en el botón − o + de la sección para cambiar un pulso cada vez. Suelta la tecla y haz clic para ir al límite de compás anterior o siguiente. En 4/4, con 8 pulsos, ⌘ y un clic en − dejan 7. Desde 7, un clic normal en − lleva a 4 y en + vuelve a 8.

**Metrónomo**  Despliega los datos de la canción y haz clic en el compás o los BPM. Haz clic en el número para escribir el tempo o pulsa «Marcar tempo» al ritmo de la melodía. Cada pulso alterna entre fuerte, débil y silencio. Prueba el compás, la subdivisión, el sonido, el volumen y la respuesta táctil del trackpad. Al volver a hacer clic en el compás, el panel se cierra y el metrónomo sigue sonando. Solo «Guardar en la canción» guarda el tempo y el compás.

**Notas y traducción**: abre Notas o Traducción en una sección. No se abren a la vez. Mantén Command y pulsa notas, traducción o plegado para hacer lo mismo en toda la canción.

**Plegar / desplegar**: la flecha del encabezado; también con doble clic.

**Ir a una sección**: al elegirla en el editor, o al hacer doble clic en la vista previa, esa sección se alinea con la línea bajo la información de la canción.

**Reordenar**: mantén pulsado el botón izquierdo y arrastra. Suelta en la mitad superior para insertar antes, en la inferior para después; cerca del borde superior la lista se desplaza sola. El editor no pega un identificador de sección en la letra.

**Imagine y eliminar**: mantén pulsado el botón derecho y arrastra (dos dedos en el trackpad, sin pulsar). Hacia la derecha sale el botón azul de Imagine a la izquierda; hacia la izquierda sale el botón rojo de eliminar a la derecha. Un clic derecho sin arrastrar sigue abriendo el menú de la sección.

**La altura del editor** crece con el contenido. Con el cursor dentro, la rueda sigue desplazando la página.
"""),
        Section(icon: "sparkles", title: "Imagine", bodyMarkdown: """
Primero rellena en Ajustes la URL del proveedor y la clave de API. El nombre del modelo puede quedar vacío. Se recomienda un modelo grande.

**Dónde empezar**:
- **Imagine** (a la izquierda de Exportar): toda la canción
- **Imagine de sección** (arrastre largo con el botón derecho hacia la derecha, botón azul a la izquierda; dos dedos en el trackpad, sin pulsar): solo esa sección

Elige **Traducción**, **Creativo** o **Furigana**.

**Traducción**:
- Elige el idioma; se recuerda la próxima vez
- Las instrucciones extra son opcionales; el aviso puede quedar vacío
- Las secciones sin letra se saltan; las notas no se tratan como letra
- Solo acepta y escribe el campo Translation: las notas nunca se guardan como traducción y la letra y las notas permanecen intactas

**Creativo**:
- Reescribe a partir de lo que ya tiene la canción; las secciones cantadas nuevas o reescritas en otro idioma exigen por defecto traducción línea a línea, notas útiles y (si hay kanji japoneses) furigana, y al cambiar la letra debe entregarse una nueva traducción acorde al texto final
- **Por qué a veces no hay traducción**: la traducción por defecto solo se omite si la letra coincide con el idioma de tu instrucción (o una variante ortográfica/regional del mismo idioma), en secciones instrumentales sin letra o cuando pides explícitamente «solo letra» o «sin traducción» (dos idiomas distintos nunca omiten la traducción por compartir kanji o letras latinas, y esta excepción no omite el furigana japonés)
- Pide confirmación primero. Command+Z puede deshacer el cambio. El modelo aún puede equivocarse
- En toda la canción, Seguir el formato actual viene activado y alinea las respuestas por ID de sección (nunca sobrescribe la sección equivocada aunque cambie el orden); si faltan secciones, hay duplicados, ID desconocidos, campos mal ubicados o incompletos, conserva el original y realiza como máximo una corrección dirigida antes de detenerse indicando la sección y el campo afectados
- **Cómo conservar las secciones originales al ampliar**: usa Imagine de sección para una sola parte, mantén activado Seguir el formato actual en toda la canción para conservar los ID, o añade secciones nuevas alrededor de las existentes desde Harness (MCP) sin alterar los ID, la letra, las notas ni las lecturas previas
- Puede completar un título, idioma, tempo, tonalidad y compás en blanco. El título va al campo de título, no a Ideas
- Lo creativo de Imagine de sección envía la canción entera para el estilo y solo escribe de nuevo la sección actual
- Imagine de sección no puede cambiar la canción entera ni otras secciones. Se detiene con un aviso y no escribe nada

Mientras el modelo trabaja, pulsa `Command-Esc` para cancelar. Una respuesta cancelada no se escribe en la canción.

Mientras Imagine trabaja en una sección, solo esa sección muestra una máscara roja clara y rechaza ediciones y otras acciones dentro de ella. Las demás secciones siguen usables. Si el pedido es de toda la canción, cada sección lleva la misma máscara roja clara. Al terminar, o al interrumpir con Command-Esc, la máscara desaparece y esas secciones vuelven a aceptar entrada. La lista de canciones y los ajustes no se tapan.

Las solicitudes para toda la canción también desactivan la información de la canción, las ideas y ajustes, la adición de secciones y su reordenación. Las solicitudes de una sección permiten editar las demás y solo actualizan los campos permitidos para esa tarea.
"""),
        Section(icon: "link", title: "Trabajar con un Harness (MCP)", bodyMarkdown: """
**1. Activa MCP y comparte la canción de ejemplo**
Crea *Faro nocturno* con dos secciones de letra. Abre Ajustes → Gestión de acceso MCP, activa MCP y abre la guía de conexión. Copia el formato de tu IDE local, pégalo y recarga sus ajustes. Elige la canción en Permisos compartidos y permite la escritura.

Cualquier IDE local compatible con MCP stdio puede conectarse. Los permisos se aplican de inmediato a todas las conexiones. Los IDE no pueden leer, exportar ni cambiar claves API, endpoints de modelos ni otras credenciales.

Consulta la guía de conexión y las reglas de trabajo · `MCP_CONNECT.md` · `workflow_get`

**2. Pedir en Codex que la IA reescriba la sección 2 (máscara, cancelación y edición normal)**
En tu sesión conectada de **Codex CLI**, pide en lenguaje natural, por ejemplo: «Reescribe la segunda sección de *Faro nocturno* y conserva sin cambios la primera sección y todo lo demás.»
- **Por qué aparece la máscara**: al iniciar una ronda de escritura, Simple Melody cierra primero la entrada local lista para guardarse (si estás componiendo texto con un método de entrada o escribiendo un BPM incompleto, pide al Harness que espere), crea una copia privada cifrada de los datos afectados y cubre las ventanas con **Edición de la biblioteca bloqueada**, mostrando el origen y los elementos pendientes. Así se evita que tus cambios manuales choquen con el borrador de la IA; todo se prepara en borrador y se guarda de una vez al cerrar la ronda.
- **Cómo cancelar**: pulsa `Esc`, `⌘Esc` (`Command-Esc`) o **Cancelar la ronda** en cualquier momento para descartar el borrador sin guardar y desbloquear las ventanas sin alterar la biblioteca guardada (si pasan unos 2 minutos sin actividad o se corta la conexión, la ronda también se cancela y se desbloquea).
- **Imagine tiene su propio atajo**: la función integrada **Imagine** solo coloca una máscara roja clara sobre la sección o el editor activo (la lista de canciones y Ajustes siguen usables) y se cancela con `⌘Esc` (`Command-Esc`); pulsar solo `Esc` no cancela Imagine.
- **Consultas de solo lectura y edición manual**: las consultas de solo lectura sobre canciones o carpetas autorizadas no muestran la máscara ni interrumpen tu trabajo. Cuando no hay ninguna ronda de escritura de Harness en curso, la edición manual, la reordenación y el deshacer funcionan con normalidad y permanecen en local.

**3. Mover una canción entera a la Papelera (permiso extra y revisión local)**
Por ejemplo, pide en **Codex CLI**: «Mueve *Faro nocturno* a la Papelera.»
- **Hace falta permiso adicional**: Activa **Permitir escritura y edición** y aprueba cada traslado a la Papelera en este Mac.
- **Revisa en la app el título guardado, la carpeta y el ID estable**: vuelve a Simple Melody y comprueba en la hoja nativa el nombre declarado por el IDE, el bloque separado **Motivo indicado por el origen**, y la línea **Biblioteca guardada** con el título oficial, la ruta de carpeta mostrada en la tarjeta, el número de secciones e ideas y el ID estable de la canción (las rutas muy largas pueden acortarse en el resumen, así que comprueba también el ID estable).
- **Qué mirar si cambió de nombre o carpeta en la misma ronda**: si la IA renombró, movió o añadió secciones/ideas a *Faro nocturno* antes en esa misma ronda, la tarjeta muestra primero **Biblioteca guardada** con los datos reales guardados y después otra línea **Borrador de esta ronda** con el título, la ruta y los conteos propuestos, para que identifiques la canción original antes de decidir.
- **Denegar frente a aprobar y esperar el envío**: pulsar **Denegar** (o `Esc` / `⌘Esc`) rechaza la solicitud y cancela toda la ronda sin guardar; la canción permanece en su carpeta (también caduca y se cancela tras unos 2 minutos sin respuesta). Pulsar **Mover a la papelera** solo **prepara** el traslado dentro de la ronda; la canción no pasa realmente a la Papelera hasta que el Harness termina y confirma la ronda. Si antes se cancela, caduca o se desconecta, la canción no se mueve.
- **Alcance de la búsqueda habitual**: la lista y la búsqueda normales de MCP solo cubren canciones autorizadas dentro de la biblioteca (por título, artista, álbum y etiquetas) y omiten la Papelera y las carpetas no autorizadas.

**4. Más aprobaciones de borrado, lectura explícita de la Papelera, ajustes generales y protección local**
- **Eliminar secciones de letra**: La aprobación es el ajuste inicial. La eliminación automática incluye la última sección.
- **Eliminar lecturas e ideas por separado**: **Solicitar eliminación de lecturas** y **Solicitar eliminación de ideas** exigen siempre aprobación local caso por caso (sin Aprobar siempre). **Editar canciones** permite añadir lecturas, corregir la fonética en su sitio o conservar los ID estables ante desplazamientos inequívocos, pero no puede esquivar la aprobación ni reasignar un ID de lectura existente a otra aparición del mismo carácter.
- **Eliminar carpetas normales por separado**: **Solicitar eliminación de carpetas** exige ámbito de **Carpeta específica** o **Toda la biblioteca** y siempre pide aprobación local (la Papelera del sistema y sus subcarpetas nunca se pueden borrar). Admite dos modos: **Disolver carpeta** (elimina la carpeta y sube sus subcarpetas y canciones directas a la carpeta superior o a la raíz) y **Eliminar carpeta y mover contenido a la papelera** (elimina todo el subárbol y mueve todas sus canciones a la Papelera; requiere también **Solicitar traslado a la papelera** si hay canciones). La hoja de confirmación muestra la ruta objetivo, el destino o el listado completo afectado antes de decidir.
- **Acceso de solo lectura a la papelera**: al activar **Acceso de solo lectura a la papelera** por separado, el origen puede consultar la Papelera y sus subcarpetas solo cuando pidas explícitamente revisarla (puede otorgarse sin acceso a la biblioteca activa; es estrictamente de solo lectura y no restaura ni se mezcla con borradores de escritura).
- **Solicitar cambios en ajustes generales**: al activar **Permitir solicitudes para cambiar ajustes generales**, el origen puede proponer cambios individuales de **Tema**, **Tamaño de letra** o **Idioma de la interfaz** fuera de una ronda de escritura (también puede concederse por separado). Cada cambio muestra los valores anterior y nuevo en una tarjeta local y solo se aplica al pulsar **Aplicar este cambio**.
- **Límite de frecuencia y Actividad reciente**: Las solicitudes repetidas pueden activar una pausa. Se conservan hasta 50 conexiones y operaciones locales.

**5. Revertir toda una ronda y resolver conflictos**
Tras confirmarse una ronda, puedes pedir al **sesión original del puente** que la confirmó (por ejemplo, pedir a Codex que revierta esa ronda; esa misma sesión puede solicitarlo y Simple Melody siempre pedirá tu confirmación local), o bien pulsar `⌘Z` (`Command+Z`) en Simple Melody o abrir **Edición → Revertir cambios de Harness**. Revisa las canciones, rutas de carpeta e ID estables listados y pulsa **Revertir toda la ronda** (pulsar **Cancelar** mantiene el estado actual y conserva el registro para revertir).
- **Si luego escribiste una línea a mano**: supón que tras retocar la IA la sección 2 de *Faro nocturno*, añadiste una línea manual (o cambiaste título, tonalidad, artista, etiquetas o BPM). El primer `⌘Z` deshace primero tu cambio manual; pulsar `⌘Z` una segunda vez abre la confirmación para revertir la ronda de Harness.
- **Si Imagine está trabajando**: Imagine y la reversión de ronda son excluyentes. Mientras Imagine corre, una solicitud externa devuelve ocupado y `⌘Z` o el menú no ejecutan la reversión (si Imagine empieza con el diálogo ya abierto, al confirmar se indicará que lo intentes de nuevo cuando Imagine termine o se cancele). El registro se conserva para reintentarlo al terminar Imagine o cancelarlo con `⌘Esc`, aunque si Imagine guarda cambios en una canción de esa ronda, revertirla después provocará un conflicto.
- **Si el objetivo ya cambió**: si una canción tocada por esa ronda se editó o movió después, o si cambió su posición original o el orden de las canciones vecinas en su carpeta, la reversión se detiene con **No se pudieron revertir los cambios** (*Parte de la biblioteca cambió. Se conservarán los cambios de la ronda.*) para no sobrescribir tu trabajo nuevo.
- **Las copias de ronda no se pueden explorar**: Simple Melody guarda automáticamente registros privados cifrados hasta de las 10 rondas de escritura más recientes. No se pueden explorar ni abrir como archivos; para copias navegables a largo plazo usa **Ajustes → Datos → Copia de la biblioteca en un paso**.
- **Ante un conflicto al revertir**: **conserva el estado actual de la biblioteca**, revisa los cambios (haciendo primero una copia completa si lo necesitas) y ajústalo a mano. **No pidas al modelo que reescriba de memoria el borrador anterior**, porque puede alterar el texto, las lecturas o los datos de la canción.
"""),
        Section(icon: "music.note.list", title: "Vista previa", bodyMarkdown: """
Pulsa el icono de vista previa en la barra (no se abre a la vez que Ideas o Ajustes).

La vista previa muestra:
- Título + artista arriba
- Lista de secciones con resaltado al desplazarse
- La sección activa usa el color de acento y una letra un poco mayor

**Texto pequeño bajo la sección** (se elige en Ajustes):
- **Notas**: un pie gris bajo todo el bloque de letra
- **Traducción**: cada línea de letra va con la línea gris de traducción del mismo índice. Las líneas en blanco mantienen el alineado; las de más se conservan

**Interacción**:
- Clic en una sección del editor → la vista previa la alinea con la línea bajo la información de la canción y la resalta
- Doble clic en la vista previa → el editor la alinea con esa misma línea, luego parpadea y enfoca el cursor
"""),
        Section(icon: "square.and.arrow.up", title: "Importar / Exportar", bodyMarkdown: """
**Exportar**: pulsa Exportar en la barra
- Exportar como texto (toda la información) → un `.smelody.txt` completo (datos, letra, furigana, traducción, notas, ideas)
- Exportar por contenido: marca letra, traducción, furigana, notas, ideas y los pulsos de la sección, y luego exporta. Marcar los pulsos de la sección escribe `Beats:`. Desmarcarlo omite esa línea, y el compás de la canción `Beat:` se queda. Marcar solo los pulsos de la sección basta para exportar. Si solo marcas furigana, la letra va con él. Los campos sin marcar llegan vacíos y no se inventan
- Los archivos nuevos usan texto con versión y posiciones de lectura en `Annotations:`. Los bloques antiguos `Ruby:` siguen admitiéndose
- Carpeta / varias canciones → exportación por lotes (toda la información)

**Importar**: pulsa Importar en la barra
- Admite `.smelody.txt`
- La importación múltiple deja las canciones en la raíz

**Copia de seguridad**:
- Varias canciones → clic derecho → copia por lotes
- En Ajustes también se puede copiar toda la biblioteca, con carpetas
"""),
        Section(icon: "gearshape", title: "Ajustes", bodyMarkdown: """
Pulsa el engranaje. Ajustes se abre en la **columna derecha** y no tiene botón de cerrar. Vuelve a pulsarlo, o pasa a Ideas / vista previa, para salir.

**Tema**: Seguir el sistema / Claro / Oscuro

**Tamaño de letra**: el control solo cambia el texto; las ventanas y el ancho de las columnas no se mueven

**Idioma**: una lista, más Seguir el sistema. 简体中文 / 繁體中文 / English / 日本語 / 한국어 / Español

**LLM**: URL del proveedor, nombre del modelo (opcional), clave de API. Guarda y luego prueba la conexión

**Gestión de acceso MCP**: Activa el servicio local, define permisos compartidos, consulta la guía pública, aprueba solicitudes y gestiona conexiones IDE.

**Datos**: confirmar antes de borrar; copia de la biblioteca de un clic

**Habilidades integradas**: exporta las skills de letra / música a un modelo que pueda manejar archivos

**Ayuda**: registro de cambios, esta guía

**Descarga**: un menú de segundo nivel busca actualizaciones. Al iniciar lo hace en silencio y solo avisa si hay una versión nueva
"""),
        Section(icon: "arrow.counterclockwise", title: "Copia completa y restauración", bodyMarkdown: """
Ajustes → Copia guarda toda la biblioteca, incluidas carpetas, papelera, orden, fechas y lecturas. Elige `library.smelody-backup.json` en la carpeta de copia y confirma la restauración para reemplazar la biblioteca actual. Antes se guarda una copia completa de la biblioteca anterior y después se muestra su ubicación. Los archivos antiguos `.smelody.txt` se siguen importando como obras nuevas, sin restaurar los ID ni toda la estructura de carpetas. El nuevo texto conserva líneas vacías e ideas de varias líneas. Las claves API se guardan en el llavero del sistema; si falla la migración se conserva el valor anterior y puede reintentarse en Ajustes.

Las copias cifradas por ronda que crea Harness (MCP) al escribir son privadas para cancelar o revertir rondas completas, **no se pueden explorar** y no sustituyen la copia completa manual. Restaurar una copia completa invalida los registros previos de reversión de Harness y cierra las conexiones MCP activas.
"""),

    ]
}
