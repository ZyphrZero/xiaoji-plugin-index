# xiaoji-plugin-index

「小叽按键」（`XiaoJiAutoKey.exe`）的公开插件索引仓库，遵循 `xiaoji.plugin-index`（`schema_version: 1`）静态索引规范。

> **收录边界**：本仓库**仅登记对外开放的插件**（如公开输出驱动与通用功能扩展）。内部或受限插件不在本索引中登记，也不上传至本仓库 Releases。

## 在线索引地址

```text
https://zyphrzero.github.io/xiaoji-plugin-index/v1/index.json
```

## 客户端配置方式

将仓库根目录的 `plugin-indexes.json` 复制到 `XiaoJiAutoKey.exe` 同级目录（与 `plugins/` 并列）：

```json
{
  "schema_version": 1,
  "proxy": "system",
  "indexes": [
    {
      "name": "小叽官方插件源",
      "url": "https://zyphrzero.github.io/xiaoji-plugin-index/v1/index.json"
    }
  ]
}
```

或在主仓库打包正式发布压缩包时通过 `-PluginIndexes` 参数直接注入：

```powershell
.\scripts\package-release.ps1 -PluginIndexes E:\GitHub\xiaoji-plugin-index\plugin-indexes.json -Force
```

配置后打开程序「插件与输出 → 插件中心 → 发现」，点击「刷新」即可检查并安装或更新公开插件。

## 维护者发布流程

前提：已在主仓库构建 `xiaoji-plugin` 工具（`cargo build --release --locked -p xiaoji-plugin-tool --bin xiaoji-plugin`），且本机 `gh` 已登录。

### 1. 使用发布脚本（推荐）

先本地演练校验（不上传 Release、不修改文件）：

```bash
./scripts/publish-plugin.sh /path/to/plugin.xjplugin --dry-run
```

确认无误后正式上传 GitHub Release 资产并更新 `v1/index.json`：

```bash
./scripts/publish-plugin.sh /path/to/plugin.xjplugin --author "ZyphrZero"
git add v1/index.json
git commit -m "feat(index): publish <plugin-id> v<version>"
git push
```

推送到 `main` 分支后，GitHub Actions（`.github/workflows/pages.yml`）会自动复验 `v1/index.json` 并部署到 GitHub Pages。

### 2. 撤下存在缺陷的历史版本

不要删除已发布的条目或原地替换已有 `.xjplugin` 字节（大小与 SHA-256 已绑定版本）。在 `v1/index.json` 对应 `releases` 条目中添加 `withdrawn` 说明并推送即可：

```json
"withdrawn": "存在已知问题，请升级至新版本。"
```
