# MoVoice Tweak

使用 GitHub Actions 自动构建 MoVoice 的 `.deb` 包。

## 使用 GitHub Actions 编译

1. 登录 GitHub，创建一个 Public 仓库，例如：`movoice-tweak`。
2. 将项目文件上传到仓库根目录或相应文件目录。
3. 在仓库中创建 `.github/workflows/build.yml`。
4. 提交后，在仓库的 **Actions** 页面选择构建工作流并运行。
5. 构建完成后，从工作流运行详情中的 **Artifacts** 下载生成的 `.deb` 包。

## 快速上传方式

```bash
cd movoice-tweak
git init
git add .
git commit -m "Movoice tweak"
git branch -M main
git remote add origin https://github.com/miziwww/movoice-tweak.git
git push -u origin main
```

## 注意事项

- 仓库可以是 Public；如果构建脚本包含私密信息，请使用 GitHub Secrets。
- 工作流文件必须位于 `.github/workflows/`目录下。
- 生成的包建议作为 GitHub Actions Artifact 发布，或随 Release 分发。
