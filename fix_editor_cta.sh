#!/system/bin/sh
# 不替换安全中心，只改 MediaEditor 自己的联网同意偏好（SharedPreferences）
#
# 已核实的作用链：
#   点击“使用” -> LegendaryActivity.t0()
#   -> BaseGalleryPreferences$a.a() 读 can_connect_network
#   -> false: 调用 Lud/j.b() 发 miui.intent.action.SYSTEM_PERMISSION_DECLARE
#   -> 安全中心 SystemAppPermissionDialogActivity 判定
#        “SystemAppPDA: can't launch this for out of whiteList, com.miui.mediaeditor”
#        然后 setResult(-2) + finish()
#   -> MediaEditor 收到 onNotAllowed cta -> 再次发起，形成循环
#   -> true: 跳过 CTA，直接走网络检查并继续
#
# 本脚本只写 /data/user/0/com.miui.mediaeditor/shared_prefs 下的两个 xml：
#   com.miui.mediaeditor_preferences.xml
#   com.miui.gallery_preferences_new.xml
# 写入 can_connect_network=true（应用自己的联网/协议同意标记）。
# 不碰系统分区、安全中心 APK、其他应用，不联网、不上传、不安装任何东西。
#
# 用法（需 root）：
#   su -c "sh /sdcard/fix_editor_cta.sh"                  # 应用修复
#   su -c "sh /sdcard/fix_editor_cta.sh restore <备份目录>" # 从备份还原
# 备份只保存在：
#   /data/local/tmp/leica_editor_prefs_backup_<时间>/shared_prefs
#   （root 新建的 0700 目录，保留属主/SELinux，仅用于本应用还原）
#
# 说明：脚本只操作 com.miui.mediaeditor 自己的数据目录；
# 不改 /sdcard 下共享目录、不改其他应用的 shared_prefs、不碰系统分区与安全中心。
# 复制到 /data/local/tmp 的只是该应用的两个普通偏好文件（cta/联网同意标记），
# 不复制密码库、密钥或其他应用数据；备份目录权限为仅 root 可读。

PKG=com.miui.mediaeditor
DATA=/data/user/0/$PKG
PREFS=$DATA/shared_prefs
STAMP=$(date +%Y%m%d_%H%M%S)
LOCAL_BACKUP=/data/local/tmp/leica_editor_prefs_backup_$STAMP
G=$PREFS/com.miui.gallery_preferences_new.xml
D=$PREFS/com.miui.mediaeditor_preferences.xml

[ -d "$DATA" ] || { echo "找不到 $DATA，应用未安装或未运行过"; exit 1; }
[ -d "$PREFS" ] || { echo "找不到 $PREFS，请先打开一次相册编辑器"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "需要 root 运行：su -c \"sh /sdcard/fix_editor_cta.sh\""; exit 1; }

if [ "$1" = restore ]; then
  SRC="$2"
  [ -d "$SRC/shared_prefs" ] || { echo "备份目录无效：$SRC（应包含 shared_prefs 子目录）"; exit 1; }
  am force-stop "$PKG" 2>/dev/null
  cp -a "$SRC/shared_prefs/." "$PREFS/" || { echo "还原失败"; exit 1; }
  echo "已从 $SRC 还原，并停止 MediaEditor。"
  exit 0
fi

echo "===== 1) 修改前状态 ====="
for f in "$G" "$D"; do
  if [ -f "$f" ]; then
    echo "--- $f"
    grep -E 'can_connect_network|required_agreements_allowed|has_shown_networking_agreements' "$f" 2>/dev/null
  else
    echo "--- 缺失: $f"
  fi
done

echo
echo "===== 2) 停止应用并备份 ====="
am force-stop "$PKG" 2>/dev/null
# 仅 root 可读的备份目录，避免其他应用读取
umask 077
mkdir -p "$LOCAL_BACKUP" || { echo "创建备份目录失败，已停止"; exit 1; }
chmod 0700 "$LOCAL_BACKUP" 2>/dev/null
cp -a "$PREFS" "$LOCAL_BACKUP/" 2>/dev/null || { echo "备份失败，已停止，未做任何修改"; exit 1; }
chmod 0700 "$LOCAL_BACKUP/shared_prefs" 2>/dev/null
echo "本地备份（可还原）：$LOCAL_BACKUP/shared_prefs"

owner=$(stat -c '%u:%g' "$DATA" 2>/dev/null)
[ -n "$owner" ] || { echo "无法读取应用属主，已停止"; exit 1; }
echo "owner=$owner"

# 沿用现有 prefs 文件的 SELinux label，保证 app 可读
label=""
for ref in "$G" "$D" "$PREFS/camera_preferences.xml"; do
  if [ -f "$ref" ]; then
    label=$(ls -Zd "$ref" 2>/dev/null | awk 'NR == 1 { print $1 }')
    break
  fi
done
[ -n "$label" ] || label=$(ls -Zd "$PREFS" 2>/dev/null | awk 'NR == 1 { print $1 }')
[ -n "$label" ] || { echo "无法读取 SELinux label，已停止"; exit 1; }
echo "selinux label=$label"

echo
echo "===== 3) 原子写入 can_connect_network=true ====="
set_label() {
  # 依次尝试系统 chcon、toybox chcon，失败则返回非 0 让人工决定
  if command -v chcon >/dev/null 2>&1; then chcon "$label" "$1" 2>/dev/null && return 0; fi
  if [ -x /system/bin/toybox ]; then /system/bin/toybox chcon "$label" "$1" 2>/dev/null && return 0; fi
  if command -v toybox >/dev/null 2>&1; then toybox chcon "$label" "$1" 2>/dev/null && return 0; fi
  return 1
}

set_bool_true() {
  f="$1"
  key="can_connect_network"
  tmp="${f}.tmp.$$"
  if [ -f "$f" ]; then
    # 保留其它所有行；替换已有 key；不存在则插入到 </map> 前
    awk -v k="$key" '
      BEGIN { done = 0 }
      $0 ~ ("<boolean name=\"" k "\" ") {
        print "    <boolean name=\"" k "\" value=\"true\" />";
        done = 1; next
      }
      /<\/map>/ && !done {
        print "    <boolean name=\"" k "\" value=\"true\" />";
        done = 1
      }
      { print }
      END { if (!done) exit 2 }
    ' "$f" > "$tmp" || { rm -f "$tmp"; return 1; }
  else
    printf '%s\n' '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>' '<map>' '    <boolean name="can_connect_network" value="true" />' '</map>' > "$tmp" || { rm -f "$tmp"; return 1; }
  fi
  chown "$owner" "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  chmod 0660 "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  if ! set_label "$tmp"; then
    echo "警告：无法给临时文件设置 SELinux label，已停止写入"
    rm -f "$tmp"
    return 1
  fi
  mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  # 确保最终文件属性正确
  chown "$owner" "$f" 2>/dev/null
  chmod 0660 "$f" 2>/dev/null
  set_label "$f" >/dev/null 2>&1
  return 0
}

set_bool_true "$D" || { echo "写入失败：$D"; exit 1; }
set_bool_true "$G" || { echo "写入失败：$G"; exit 1; }

echo "--- 写入后校验 ---"
ok=1
for f in "$D" "$G"; do
  if grep -q '<boolean name="can_connect_network" value="true"[[:space:]]*/>' "$f"; then
    echo "OK  $f"
  else
    echo "FAIL $f"
    ok=0
  fi
done
[ "$ok" = 1 ] || { echo "校验失败，建议立即还原：su -c \"sh /sdcard/fix_editor_cta.sh restore $LOCAL_BACKUP\""; exit 1; }

echo
echo "完成。请重新打开：相册 → 编辑 → 传奇一瞬/云端二瞬 → 使用。"
echo
echo "还原命令："
echo "  su -c \"sh /sdcard/fix_editor_cta.sh restore $LOCAL_BACKUP\""
echo "或手动："
echo "  am force-stop $PKG && cp -a $LOCAL_BACKUP/shared_prefs/. $PREFS/"

echo
echo "若仍出现权限声明，抓日志："
echo "  su -c \"logcat -b main -d | grep -E 'SystemAppPDA|onNotAllowed cta|SystemAppPermissionDialogActivity|CTA' | tail -n 80\""
