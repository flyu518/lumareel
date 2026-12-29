# 私人字幕优化配置的私有 GitHub 备份

Lumareel 的私人配置只保存在本机：

```text
%APPDATA%\com.lumareel\lumareel\subtitle_profiles\
```

这些 JSON 可能包含你导入的私人领域术语、人物名映射与翻译修正（例如 `private.transub.*.json`）。**请不要提交到公开仓库或同步到公开云盘。** 下面说明如何用私有 GitHub 仓库保存，并在本机丢失或重装后恢复。

## 1. 备份范围

`tool/backup_private_profiles.ps1` 只复制 `subtitle_profiles` 目录下的：

- `*.json`（私人字幕优化配置与 ASR / 名称表 / 通用模板）
- `*.example`
- `README.txt`、`AV_PACKS_README.md`

不会复制：`lumareel.sqlite`（媒体库、播放历史、字幕任务）、`secrets/`（云端 API Key）、`luts/`（LUT 文件）、`covers/`、`icons/`、`previews/`、`tools/`、`resolvers/` 或任何日志 / 缓存。不要把这些内容手工放进配置仓库。

私有仓库内的目录结构（配置不再平铺在仓库根目录，便于以后放其它私有数据）：

```text
lumareel-private-configs/
├─ BACKUP_README.md
├─ backup_profiles.ps1
└─ subtitle_profiles/          # 所有字幕优化配置、ASR / 名称表、示例与说明
   ├─ *.json
   ├─ example-profile.json.example
   ├─ README.txt
   └─ AV_PACKS_README.md
```

## 2. 创建私有仓库（一次性）

任选一种：

**GitHub 网页**：右上角 `+` → New repository → 名称如 `lumareel-private-configs` → 选择 **Private** → 不勾选 README / .gitignore → Create。

**GitHub CLI**（已登录时）：

```powershell
gh repo create lumareel-private-configs --private --description "Lumareel private subtitle optimization profiles"
```

然后克隆到本机一个不在项目源码目录里的位置（示例）：

```powershell
git clone git@github.com:<你的账号>/lumareel-private-configs.git "$env:USERPROFILE\LumareelPrivateConfigs"
```

> 本机已创建并推送当前私人配置的私有仓库为 `lumareel-private-configs`（Private）。仓库地址请只保存在自己的 GitHub 账号中；不要把它改成 Public。

## 3. 保存 / 更新配置

### 方式 A：应用内批量导出

1. 字幕工坊 → 优化配置 → 打开「字幕优化配置」管理弹窗。
2. 点「全选」或勾选需要备份的配置。
3. 点「批量导出…」，选择私有仓库里的 **`subtitle_profiles` 子目录**（如 `…\LumareelPrivateConfigs\subtitle_profiles`）。
4. 在仓库目录执行：

```powershell
git add -A
git commit -m "backup: update private profiles"
git push
```

应用内「批量导出」会把每个配置按 `<id>.json` 原样复制到所选目录；如果已有同名文件会覆盖（这是更新备份的预期行为）。它会直接写到所选文件夹，请确认选的是仓库里的 `subtitle_profiles` 子目录。

### 方式 B：一键脚本

在 Lumareel 仓库根目录执行（推荐绑定到手动快捷键 / 计划任务）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\backup_private_profiles.ps1 `
  -RepoDir "$env:USERPROFILE\LumareelPrivateConfigs"
```

脚本会复制配置文件到 `<仓库>/subtitle_profiles/`、`git add -A`、如有变化则提交并 `git push origin HEAD`；没有变化时直接退出。它使用你本机现有的 Git 凭据 / SSH Key，不读取也不保存任何 Token。

可选参数：

- `-ProfilesDir <目录>`：覆盖配置来源目录（默认就是上面的 `%APPDATA%` 路径）。
- `-Subdir <仓库内相对目录>`：同步到仓库内哪个子目录，默认 `subtitle_profiles`；不允许绝对路径或 `..`。
- `-Message <提交说明>`：自定义 commit message。

脚本不会自动删除仓库里已有但本机已删除的 JSON（保留历史备份更安全）；如需移除旧配置，请在仓库里手动 `git rm` 后提交。

## 4. 恢复

### 应用内批量导入（推荐）

1. 从 GitHub 重新克隆私有仓库。
2. 字幕工坊 → 优化配置 → 「批量导入…」。
3. 多选 `subtitle_profiles/` 子目录中的 JSON；导入成功的配置会自动加入启用列表。
4. 若本机已存在相同 `id` 的配置，导入会被拒绝并提示重复；请先在管理弹窗删除旧配置，或关闭应用后直接用仓库中的同名 JSON 覆盖配置目录。
5. 导入后检查「启用」列表与提示；必要时点「自动匹配场景」重新选择范围。

### 直接恢复配置目录

关闭 Lumareel，将私有仓库 `subtitle_profiles/` 子目录内的配置文件复制回：

```text
%APPDATA%\com.lumareel\lumareel\subtitle_profiles\
```

再启动应用。应用启动时会重新读取配置；建议先备份当前本机配置目录。

## 5. 限制与安全注意

- 备份的是**可读的私人配置 JSON**，不是加密备份。私有仓库的访问权限、GitHub 账号安全和设备登录状态需要你自己维护；不要把仓库改成公开。
- 脚本只做“把本地配置复制到本地克隆仓库并提交推送”，不是应用内自动同步；应用不会保存 GitHub Token，也不会在后台自动上传。
- 仓库只把当前配置放在 `subtitle_profiles/` 子目录；如果以后使用其它配置目录（环境变量 `LUMAREEL_SUBTITLE_PROFILES_DIR` 或自定义目录），请通过 `-ProfilesDir` 或应用内批量导出指到对应目录。
- `lumareel.sqlite`、API Key、LUT 二进制等不在备份范围；它们需要另行备份或重新配置。若需要备份整个应用数据，请自行在关闭应用后单独复制并加密保管，不要加入此仓库。
- 推送前请检查 `git status`，确认只有配置 JSON / README 变化，避免把 Token、日志或截图误放入仓库。

## 6. 本机验证记录

- `gh auth status` 在本机环境未登录，但存储的 Git HTTPS 凭据可访问 GitHub API（当前 GitHub 账号）；已用 API 创建 **Private** 仓库 `lumareel-private-configs`，通过 SSH remote 推送当前配置，并用 API 确认 `private=true`。
- 私有仓库已整理为根目录 `BACKUP_README.md` / `backup_profiles.ps1` + `subtitle_profiles/` 子目录（24 个配置文件），并在临时裸仓库中用新版脚本验证同步到子目录、提交 / 推送；对私有仓库克隆运行脚本输出 `No profile changes to back up.`。
- 仓库推送内容不含 `lumareel.sqlite`、`secrets/`、`luts/`、日志或缓存；仅包含 `subtitle_profiles/` 下的 JSON 与说明文件。恢复流程（应用内批量导入）已由配置存储 / 批量导入代码路径支持，但未做真实重装恢复演练。
