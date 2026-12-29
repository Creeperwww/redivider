# REDIVIDER

一款时间回溯主题的推箱子解谜游戏。

> **R E D I V I D E R** —— 正读反读都一样（回文），呼应游戏核心机制「时间回溯」。

## 玩法

推箱子（Sokoban）的规则之上，加入了核心的时间机制：

- **推箱**：把箱子推到终点（`.` 金色圆环），玩家最后站到自己的终点（`E` 青色标记）即通关。
- **时间回溯（Tab）**：按 `Tab` 进入时间模式，`Q` / `E` 或滚轮沿时间线移动，`Enter` / `空格` 确认回溯。
  - 所有物体会回到那一步，**只有当前操控的你留在原地**。
  - 你走过的那段路会变成「记录」，之后你每走一步，记录就沿旧路跟一步，还能替你推动挡路的箱子和自己（因果效应）。
- **其他操作**：方向键 / WASD 移动，`Z` 撤销，`R` 重来，`N` 下一关，`Ctrl+P` 进入内置关卡编辑器。

## 在线试玩

https://Creeperwww.github.io/redivider

## 技术

- 引擎：Godot 4.8（GDScript，纯逻辑 + 代码自绘，无外部素材）
- 渲染器：GL Compatibility，Web 导出禁用线程（无需 COOP/COEP 跨域隔离头）
- 源码见 [`src/`](src/)，网页版在仓库根目录

## 目录

```
.
├── index.html      # Web 版入口（GitHub Pages 直接 serve）
├── index.wasm      # Web 版 WebAssembly 主程序
├── index.pck       # 打包资源
└── src/            # Godot 工程源码
    ├── scripts/    # 关卡数据 / 核心规则 / 渲染 / 编辑器
    ├── scenes/     # 场景
    └── tests/      # 自动化测试
```
