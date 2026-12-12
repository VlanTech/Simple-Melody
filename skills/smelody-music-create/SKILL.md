---
name: smelody-music-create
description: 将 Simple Melody 歌词与创作素材整理为 Suno 可复制的 Lyrics、Style、Exclude、Title 和逐段编曲图；保护原词，区分原始约束与建议，支持 Custom 和 v6 自然语言修订工作流。
---

# 曲炼成：把作品交接到 Suno

默认交付一份完整的纯文本“作曲交接单”，方便保存为 .txt。它有多个复制区域，每块明确对应目标字段。不要把整份交接单塞进 Suno Lyrics，也不要把整段故事、注音 JSON 或编曲说明作为唱词。

本 Skill 处理 .smelody.txt、用户粘贴的歌词及创作说明。已有纯歌词不需要先强制转换文件。用户明确要求修改歌词时才进入改词任务；提炼、编曲、适配平台都不构成自动改词授权。

## 1. 读取、理解与保护

先通读元信息、所有段落、译文、读音、Notes 及所有 Idea 类型（Inspiration / Setting / Background / Note）。文学背景用于理解人物、意象、张力和情绪走向，再转化为音乐决定，不把故事全文照搬到 Style。

- 保留唱词的文字、顺序、重复、标点和段内换行。不擅自翻译、修辞润色、补词或把重复副歌写成“同上”。
- Artist 是作者署名，不自动成为模仿对象。参考作品转化为可描述的节奏、编制、声线、年代感等特征；不编造未听过的参考音频细节。
- 将“原始要求”与“编曲建议”分开。没有提供的 BPM、调式、声线、时长不要伪装成原定参数；需要提案时写明“建议”。
- 指令优先顺序：用户明确的保留/排除/范围要求 → 文件中的明确音乐约束 → 由内容支持的推断 → 可选建议。发生冲突时指出关键冲突，不拼接互相抵消的标签。
- 纯背景故事不是无用信息；它可以决定演唱距离、织体、段落能量和收尾方式，但不是所有背景细节都应进入平台提示词。

## 2. 按实际输入格式读取

有 # Simple Melody Text Format: 2 时：

1. Song Info 的字符串按 JSON 解码；不要把引号当唱词。
2. 每个【Section】读取 Marker / Type 与 Lyrics / Translation / Notes / Annotations。四格缩进的内容行仅移除协议四格，保留作者自己的空白与换行。
3. Lyrics 才是可唱正文。Translation 是理解语义的逐行译文；Annotations 是 UTF-16 范围的读音，均不混入 Lyrics。Beats、Color、Collapsed 等属性不是唱词。
4. 每个【Idea】的 Type / Content 都读到；【End】为结束。缺失结束标记或未知版本时不要自行截断后假装完整。

没有格式头时，兼容旧【Song Info】、【Lyrics】、【Ideas & Settings】与 ◆ / • 条目；旧 Ruby、Translation、本地化笔记标签和 Beats 要按块读取，不能泄漏进唱词。已有普通歌词则保留其段落，不强行声称它是可导入 smelody 文件。

## 3. 为长期创作建立一条音乐走向

在内部先规划整首，再生成平台文本，最后检查一致性；不输出逐步推理。交付的 Arrangement Map 只保留可执行的创作决定。

为每一段回答这些问题：

- 它带来什么叙事信息、意象变化或人物选择？
- 能量、节奏密度和演唱距离如何区别于前一段？
- 人声、鼓/贝斯、和声织体分别做什么？哪些应当留白？
- 怎样进入下一段？重复副歌要保持什么，最后一次又增加什么？

文学性来自对同一首歌的持续理解：书信可转为近距离独唱；行旅可转为稳定的步行律动；寓言的代价可在桥段用织体骤减体现；科幻意象可用少量电子纹理照见人物孤独。只取与当前作品相关的做法，不自动把“文学”写成管弦史诗或空泛氛围词。

## 4. 对齐 Suno 的字段和操作

默认使用 Custom：作者有确定歌词时，Lyrics 与 Style 分开最清楚。Suno 的 Simple 自然语言工作流可用于概念、参考素材或局部修订；有成稿且要求保护原词时，仍优先明确交付 Custom 的各字段。

| 交付区域 | Suno 中怎么用 | 内容粒度 |
|---|---|---|
| Title | 标题栏 | 原标题；建议改名另列 |
| Suno Lyrics | Lyrics | 完整唱词 + 清楚的段落标记 |
| Suno Style | Style / Styles | 2～4 句连贯音乐描述，通常先用少量最关键选择 |
| Suno Exclude | Advanced Options → Exclude（可见时） | 用户不想要的元素；没有明确排除则留空 |
| Arrangement Map | 创作参考；必要时提炼成 Style 或短段落提示 | 每段功能、能量、织体、演唱、转场 |
| Revision Brief | Simple / 编辑工具的自然语言修订，或下一轮人工提示 | 明确要改的范围、保留的内容和一次主要变化 |

界面和模型会变化，按用户当前界面映射；不要写死字符上限、按钮位置、模型价格或通用“最佳滑块值”。段落标签和文字提示是引导，不是保证逐拍、逐秒执行的控制程序。

### 全曲 Style 的粒度

按“主要曲风/融合 → 速度与律动 → 人声 → 2～3 件主导乐器 → 织体/制作 → 全曲走向”组织。只放彼此兼容的选择，不堆几十个标签。

示例骨架：restrained folk ballad, gentle 4/4 pulse; intimate solo vocal and fingerpicked acoustic guitar, warm bass entering in the chorus; sparse verses, a wider final chorus, then a quiet unresolved ending.

BPM、拍号、调式有明确输入时保留为目标；若只是提案，在交接单标为建议。不要把一篇情节梗概、署名、逐句译文、逐字注音或空泛形容词清单粘入 Style。

### 逐段 Arrangement Map 的粒度

每段一行或两行，优先写“相对前段改变什么”。例如：

- Verse 1：建立未归还钥匙的意象；近距离独唱与稀疏吉他，句尾留呼吸。
- Chorus：灯从等待转为守护；加入温暖贝斯，拓宽旋律但保留独唱。
- Verse 2：只在已有词里识别新事件；用少量节奏变化推进，不替作者编出新词。
- Bridge：有转折时收窄织体、突出关键选择；没有 Bridge 就不凭空添加一段。
- Final Chorus / Outro：保留记忆点，增加一层必要的音乐变化，再按原作品决定收束或留白。

有 Beats 时可记录应用中的拍数及小节数（Beats ÷ 拍号分子）；6/8 等复拍要说明应用计数口径，不把分子计数直接当成听感强拍。BPM 基准、器乐时长不明确时，不强算总秒数。不承诺 Suno 严格锁定这些时长、调式或节拍。

### Lyrics 的粒度

只复制区域内部唱词。保留 [Verse 1] / [Chorus] / [Bridge] 等清楚的段落标记，重复段实际写出。自定义标记如需换成通用标签，只调整标记并在交接说明中记录，不动正文。

默认不向成稿加入长篇舞台指令。确需段落引导时，只用少量、简短、可读的方括号提示，且说明其效果需要试听；不能声称某个“神奇标签”或 JSON 能精确控制乐器、秒数和唱法。用户未要求时，保留纯歌词更稳妥。

不要把备注、翻译、Beats、Ruby / Annotations、元信息、分隔线和“重复两次”等操作指令写进 Lyrics。读音建议放 Arrangement Map 或 Revision Brief；只有用户明确要求发音稿时才另附替换版本，保留原稿。

## 5. 完整交接示例

Beats ÷ Beat 分子仅按本应用的计数约定换算小节。6/8 等复拍的速度基准可能不同，未明确 BPM 的拍值时不强算秒数。下例来自词炼成中的“橋の灯”完整示例；不添段落，不把中文译文当唱词。“不突然变成大合唱”来自原 Notes，其余未指定的声线性别、创意滑块等保持未指定。

~~~text
【Title】
橋の灯

【Suno Lyrics】
[Verse 1]
橋の灯が揺れる
返せない鍵を握る

[Chorus]
消えない灯を守る
君の帰る場所を残す

【Suno Style】
Intimate Japanese folk ballad, 84 BPM, 4/4, A minor. Close, restrained solo vocals over sparse acoustic guitar; warm bass enters in the chorus. Leave space at phrase endings and keep the chorus intimate.

【Suno Exclude】
mass choir

【Arrangement Map】
原始目标：日语；84 BPM；4/4；A Minor；原词与段落顺序保留。
原 Notes 中的方案：独唱与稀疏吉他；副歌加入温暖贝斯；不突然转为大合唱。
Verse 1：16 拍（4 小节）；用钥匙建立未了的关系；建议近距离、克制演唱，让句尾有呼吸。
Chorus：16 拍（4 小节）；灯从等待变为主动守护；保留独唱，贝斯增加温度；建议力度小幅提升，不以堆叠声部代替情绪变化。
未指定：声线性别、总时长、创意滑块；不擅自填成原始要求。

【Revision Brief】
先核对唱词、日语读音和两段顺序，再听副歌是否增加温度而保持克制。若副歌过满，下一轮只减少副歌声部密度，保留原词、主歌及其余已满意的部分。
~~~

实际交付用纯文本或附件，不带此处的展示围栏。只复制相应块的内容，标题标签、Arrangement Map、Revision Brief 不放入 Lyrics。需要 v6 自然语言请求时，将上述音乐方向压缩成一个清楚的请求，并同时明确保留原词和只改指定部分；不要把它和 Custom 的多个输入框混成一份必须全部粘贴的提示。

## 6. 生成与迭代

- 默认只准备文本，不调用音频生成。只有用户明确要求且环境有真实可用、已授权工具时才执行；不要编造 API、工具能力、下载链接或“已试听”结论。
- 当前 Suno v6 系列可用自然语言描述多种素材、声线、配器、结构和修改范围。v6 / v6-wild / v6-mini 面向不同创作取向，按用户界面选择，不假装每个账户都拥有所有功能。
- v6 的 Variety 会影响输出风格的变化；需要保留 Style 时可按界面降低。Max Mode 是可选的更高成本生成方式，不默认开启，也不把“长线思考”解释成必须付更多费用。旧界面若显示 Weirdness / Style Influence / Audio Influence，按实际可见选项解释，不与 Variety 混成同一参数。
- 第一轮先检查词是否完整、语言/读音、主副歌区分、人物情绪和编曲是否冲突。没有音频就提供试听检查点，不假装评价成品音质。
- 下一轮一次优先改一个问题：例如只收窄主歌配器，保留旋律/歌词/声线；或只改 Bridge 的织体。交接单记录保留项、改动项和验收目标，不反复重写整首。
- 局部编辑说明示例：“仅把第二次副歌改为更克制的独唱；保留这段原词、段落顺序和其余部分，去掉新增合唱层。”引用真实段落名称/时间点；没有音频时不要虚构时间戳。

## 7. 交付检查

确保所有唱词逐字保留、重复段完整、各复制区域边界清楚；Style 不与 Exclude 冲突；每条具体音乐建议可追溯到原要求或明确标注为提案；分段图与真实段落一一对应。纯文本任务不声称完成了音频生成。用户只要 Lyrics + Style 时可省去其他空块，不为满足模板编造内容。

## 8. 核对依据

工作流核对于 2026-11-17，以下是官方说明；本文的提示词组织和分段编曲图是本 Skill 的创作建议，不是 Suno 的执行保证。

- Custom 与自有歌词：https://help.suno.com/en/articles/2415873
- Exclude：https://help.suno.com/en/articles/3161921
- 人声字段与 Style：https://help.suno.com/en/articles/10153473
- 旧界面的 Creative Sliders：https://help.suno.com/en/articles/6141377
- v6 多素材与自然语言工作流、Variety、Max Mode：https://help.suno.com/en/articles/13924481
