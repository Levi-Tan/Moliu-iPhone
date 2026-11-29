# 墨流 · Moliu for iPhone

独立设计的原生 SwiftUI Memos 客户端。iPhone / iOS 17+，零第三方 Swift 依赖，MIT 许可。

## 功能

- 账号密码优先，访问令牌备选；登录凭据保存在设备钥匙串。
- 同步网页头像、显示名称、邮箱和简介；支持修改名称与简介。
- 时间线、搜索、层级标签、日期热力图、随机回顾和相关记录。
- 文字、图片、Markdown、编辑、置顶、归档恢复、删除与可见性设置。
- 跟随网页端默认可见性、自动草稿、离线图片队列和幂等重试。
- 图片缓存、后台缩略图下采样，减少重复下载和滚动内存占用。
- 桌面/锁屏快速记录小组件，Siri 与快捷指令入口，文字备份导出。

## 页面与发布

墨绿色强调色与纸白底色。宽卡片与窄外边距；权限、时间与操作位于顶部同一行，标签居中、正文在下。长文按实际高度折叠，支持展开与收起。卡片内部间距小于卡片之间的间距。顶部下拉菜单切换记录、标签与回顾，无需底栏；列表顶部下拉呼出搜索；底部记录框点击后原地平滑放大为悬浮在键盘上方的圆角编辑卡片，并跟随键盘同步收起；收起保留文字、照片及单独选定的可见性。未单独修改时跟随网页默认设置。系统取消刷新时静默结束，超时、断网和认证失败仍会提示。

图标是绿底白色的圆角笔记框；可在 macOS 用 `swift Scripts/render-icon.swift` 重新渲染，不依赖第三方素材。

## AI 回顾与通知

配合 [Memos 墨流扩展](https://github.com/Levi-Tan/memos-moliu) 使用，复用网页端已有的文本生成配置；手机无需再保存 AI 密钥。

编辑器“更多”菜单中的“AI 建议标签”使用上游原生接口，仅主动点击后发送正文。设置中的“AI 回顾与通知”生成最近最多 30 条本人记录的摘要、潜在矛盾与下一步建议。每个矛盾必须引用至少两条选中笔记，手机和服务器都会校验引用；AI 不自动改写原文，可以主动保存为私密记录。

自动回顾默认关闭。开启后，仅在使用 App 并完成同步时触发，最多每天一次。通知需 iOS 授权，仅提示回顾就绪，不展示笔记正文。网页保存的 `#墨流/AI通知` 记录同步到手机时也可通知。**这属于本地与同步通知，不是 App 关闭后的实时 APNs 推送；iOS 不保证后台运行。**

26.x 使用 `/api`；认证使用 Connect JSON 保留续期 Cookie，兼容实现仍包含 `/api/v1`。目前没有 Space 管理、语音转写和完整管理员面板；旧版服务未逐版本验证。

## 选中文字收集

`moliu://new` 打开记录；`moliu://new?text=<经过 URL 编码的文字>` 将文字加入编辑器，已有草稿和图片会保留，连续调用也可以追加。确认后才发送，不会自动发布。

快捷指令中添加“获取剪贴板”→“收集文字到墨流”，将前一步输出传入“文字”。可在 iPhone 设置 → 辅助功能 → 触控 → 轻点背面绑定该快捷指令；使用时选中、复制、轻点背面。不依赖来源 App 的分享菜单，也不在后台监控剪贴板。编辑器另有系统粘贴按钮。

iOS 的编辑菜单定制接口只作用于宿主 App 内，普通 App 不能向所有其他 App 的“复制”同级菜单统一注入入口，参见 [Apple 文档](https://developer.apple.com/documentation/uikit/uieditmenuinteraction)。轻点背面使用系统[快捷指令能力](https://support.apple.com/en-ca/guide/shortcuts/apd897693606/ios)。

新记录读取当前账号 `GENERAL.memoVisibility`，新建编辑器打开时刷新；编辑已有笔记保持原可见性。离线沿用最近同步的默认值，首次读取失败回退私密。AI 报告始终显式私密，旧的待发送记录不随设置变化。

## 安装与免费签名

使用完整 Xcode 和免费 Apple 账号的 Personal Team 即可安装到自己的设备，无需购买开发者会员。免费签名通常七天有效，见 [Apple 说明](https://developer.apple.com/help/account/basics/about-your-developer-account)。

1. 打开 `Moliu.xcodeproj`，在 Xcode 登录自己的 Apple 账号。
2. 两个 Target 选择同一个 Personal Team、自动签名；也可复制 `Resources/Signing.local.xcconfig.example` 为 `Signing.local.xcconfig` 并填写 Team ID，个人配置已被 Git 忽略。
3. 连接并解锁 iPhone，信任电脑，开启开发者模式后运行。
4. 后续可双击 `安装或续签.command`。保持相同 Bundle ID 和 Team 更新安装，保留 App 数据，不要先删除 App。

### 自动续签

首次安装后双击 `启用自动续签.command`。用户级 LaunchAgent 每四小时检查，距到期三天内尝试自动更新。Mac 需开机并登录，手机需配对且可连接（USB 或可用的开发无线连接），签名钥匙串需可访问；设备离线或钥匙串锁定时稍后重试。不保存 Apple 账号密码。

日志在 `~/Library/Logs/Moliu/`，双击 `停用自动续签.command` 可停用。自动化减少手动操作，不会取消 Apple 的七天限制，也不承诺 Mac 关机时续签。SideStore 是另一种可选工具，请按其[官方文档](https://docs.sidestore.io/)处理配对与本地 VPN；某些 iOS 版本需要 nightly。本项目不会自动撤销证书或公开配对密钥。

## 开发

```sh
python3 Scripts/generate_project.py
swift test
xcodebuild -project Moliu.xcodeproj -scheme Moliu -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

`Core/` 是 Swift Package，`App/` 为原生界面、缓存与通知，`Widget/` 为独立扩展。新增文件后重新生成工程；个人签名通过本地 xcconfig 保留。

调试构建支持 `--demo` 示例内容和 `--capture` 无键盘输入截图、`--compose` 带示例文字和键盘的发布截图，`--motion-check` 演练展开、收起与恢复草稿，`--settings` 检查设置页，Release 中关闭。公开代码和构建产物不包含账号密码、令牌、个人签名、配对文件或生产数据。文字导出不包含附件原文件。
