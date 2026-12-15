# 小米 15 Ultra 官改包 · 相册编辑器「徕卡二瞬 / 传奇一瞬」CTA 循环修复

小米 15 Ultra（`xuanyuan`）官改 ROM 环境下的一个独立修复脚本：解决相册编辑器里点击云端的「徕卡二瞬 / 传奇一瞬」→「使用」时，反复弹出系统权限声明、被拒绝（`setResult(-2)`）后循环退出、看起来像闪退的问题。

脚本自包含、可随时还原：不改安全中心、不换模块、不碰系统分区，只修改 MediaEditor 自己的一个联网同意标记。

## 适用环境（实测）

| 项目 | 值 |
|---|---|
| 机型 | 小米 15 Ultra（`xuanyuan`） |
| 系统 | HyperOS `OS4.0.5.0.XOACNXM`，Android SDK 37 |
| Root | KernelSU |
| 相机模块 | 徕卡瞬间相机 r91（`Leica Moment Camera`） |
| 相册模块 | Gallery r31 Rev2（含移植的 MediaEditor） |
| 目标包名 | `com.miui.mediaeditor` |

> 云端「传奇一瞬」入口由相册模块移植提供，原厂 MediaEditor 本身没有这个入口。

## 问题原因

该功能在官改包环境中首次使用时，应用自身的联网同意标记 `can_connect_network` 为 `false`，于是走系统权限声明流程；模块移植版 MediaEditor 的签名不在安全中心的白名单内，声明被拒绝，应用收到 `onNotAllowed cta` 后再次发起，形成循环/退出。

1. 点「使用」后进入 `LegendaryActivity.t0()`。
2. `BaseGalleryPreferences$a.a()` 读 `can_connect_network`。
3. 为 `false` 时发 `miui.intent.action.SYSTEM_PERMISSION_DECLARE` 给安全中心。
4. 安全中心判定 `SystemAppPDA: can't launch this for out of whiteList, com.miui.mediaeditor`，然后 `setResult(-2)` + `finish()`。
5. MediaEditor 收到 `onNotAllowed cta` 后再次发起，形成循环/退出。
6. 把应用自己的 `can_connect_network` 置为 `true` 后，直接跳过该 CTA，进入网络检查与后续流程。

这是移植环境下的适配问题。

## 修复内容

只写以下两个 SharedPreferences 文件里的 `can_connect_network=true`：

- `/data/user/0/com.miui.mediaeditor/shared_prefs/com.miui.mediaeditor_preferences.xml`
- `/data/user/0/com.miui.mediaeditor/shared_prefs/com.miui.gallery_preferences_new.xml`

其他行为：

- 只 `force-stop com.miui.mediaeditor`，不影响其他应用。
- 写前把整个 `shared_prefs` 备份到 `/data/local/tmp/leica_editor_prefs_backup_<时间>/shared_prefs`（root 0700，无 `/sdcard` 副本）。
- 同目录临时文件写入 → 保持原属主、`0660`、SELinux label → 原子 `mv` → 写后校验。
- 不联网、不安装、不改权限数据库/安全中心/白名单/系统设置/LSPosed。

## 使用方法

需要 root。**建议先把脚本复制到 root 私有目录再执行**：

```bash
# 1) 把 fix_editor_cta.sh 放到手机，例如 /sdcard/fix_editor_cta.sh
# 2) 校验后复制并执行
su -c "cp /sdcard/fix_editor_cta.sh /data/local/tmp/fix_editor_cta.sh && chmod 0600 /data/local/tmp/fix_editor_cta.sh && sh /data/local/tmp/fix_editor_cta.sh"
```

脚本会打印本次备份目录，例如：

```text
本地备份（可还原）：/data/local/tmp/leica_editor_prefs_backup_20261215_231000/shared_prefs
```

执行完重新打开：**相册 → 编辑 → 传奇一瞬 / 云端二瞬 → 使用**。

### 还原

```bash
su -c "sh /data/local/tmp/fix_editor_cta.sh restore /data/local/tmp/leica_editor_prefs_backup_<时间>"
```

还原会先停止 MediaEditor，再把备份的 `shared_prefs` 写回它自己的数据目录并保留原属性。

## 验证结果

- 实测修复后点击「使用」可正常进入，CTA 循环消失。
- **普通重启后仍生效**：标记在持久化的 XML 中，不依赖开机脚本或常驻服务。
- 只影响 `com.miui.mediaeditor`；其他应用仍按原来的安全中心逻辑进行联网/权限声明检查。

## 卸载 / 取消生效

- 运行上面的 `restore` 命令；
- 或者清除 MediaEditor 应用数据 / 卸载重装（会一并清掉该标记）。

## 文件

| 文件 | 说明 |
|---|---|
| `fix_editor_cta.sh` | 修复与还原脚本，需 root |
| `LICENSE` | MIT 许可 |

## 致谢

感谢两位酷安作者的优秀作品，本仓库仅提供一个面向该组合环境的独立脚本：

- **江南烟雨断桥殇**（酷安）：小米 15 Ultra 官改包作者。
- **Albert_D**（酷安）：Leica Moment Camera r91 / Gallery r31 Rev2 模块作者。

本修复脚本作者：WXFffff666。与上述作者无隶属关系，亦未获得其背书。

## 许可证

[MIT](LICENSE) © 2026 WXFffff666
