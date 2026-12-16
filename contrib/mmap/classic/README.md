# VMaNGOS 转 CMaNGOS Classic v8

在 Windows x64 上用 VMaNGOS 的提取器和 Recast 生成流程构建 1.12.1.5875 地图。兼容模式只作用于独立的寻路生成器，日常 VMaNGOS 构建仍使用 v6。服务端和数据库无需重新编译或迁移。

## 从源码生成

在 VMaNGOS 源码根目录使用 PowerShell 7、CMake 和 Visual Studio 2022 x64 工具链。首次使用或更新源码后加上 `-Build`。每次都写入新目录，避免混进不匹配的旧块。

```powershell
.\contrib\mmap\classic\Generate.ps1 -Build -Client 'I:\C60WOW\World of Warcraft' -Classic 'I:\git\mangos-classic' -Threads 24
```

已打包的 tools 目录可直接运行其中的 Generate.ps1，无需编译。生成时只读客户端，按提取器的规则加载基础 MPQ 及数字补丁。字母补丁不参与本次生成。地形使用浮点高度，保留工具默认的最低高度限制，碰撞模型使用高精度选项。只需使用生成的 maps、vmaps、mmaps，保留原服务端的 dbc 和 Cameras。

CMANGOS_CLASSIC_SOURCE 指向 CMaNGOS Classic 源码。编译时导入该端的 MoveMapSharedDefines.h，并校验版本与 Detour 的关键结构大小。寻路块和交通工具使用相同的 v8 文件头。地形区分一般地面、陡坡、水域和危险液体。浅水允许步行和游泳，使用地面成本。当前 offmesh.txt 中两条连接均按地面处理。修改这份文件时需核对新增连接的通行条件。

第二轮优化保留了 52° 的坡度阈值。栅格化时，重叠的台阶踏面优先于陡坡，合并容差为不超过 0.3 码的整数个体素。机器人仍然排除陡坡。液体处理时检查上方空间，游泳按水面高度寻路。两块大陆水深超过 10 码且水底可通行时额外保留水下层，两层均使用水域通行标记。水面和水底之间没有人为添加的跳转连接。默认不生成深海疲劳区的海底路径。

生成脚本对下列地图块使用一个体素的侵蚀半径。配置键按 X、Y 排列，寻路文件名按 Y、X 排列。

| 地图 | 地图编号 | 配置键 |
|---|---:|---|
| 影牙城堡 | 33 | 2732 |
| 黑暗深渊 | 48 | 3132 |
| 黑石深渊 | 230 | 3230、3231 |
| 厄运之槌 | 429 | 3131、3132 |

小型侏儒电梯 1587 的最小区域阈值为 64，保持原有角色半径。

## 离线验证

需要与目标服务端一致的 build-playerbots x64 Release 编译产物和 Python 3.10 以上版本。将 Candidate 参数指向本次输出的目录。Baseline 参数指向原始数据目录。验证器只读取地图和 PlayerBots 源码附带的 SQL，不导入数据库，也不启动服务。

```powershell
.\contrib\mmap\classic\Test-Classic.ps1 -Candidate 'I:\C60WOW\newcmangos\data-vmangos-v8-20261213' -Baseline 'I:\C60WOW\newcmangos\data' -Python 'C:\Users\Administrator\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
```

verify.py 按当前 5875 数据集核对地图数量、模型引用、块大小、坐标、通行标记并生成 SHA-256 清单。ClassicCheck 链接实际 game.lib 及 Detour，调用 GridMap、VMapManager2、MMapManager。routes.py 从 Classic 的步行路径选择相邻、相距 5 到 90 码的坐标点对，每张图至多 12,000 组。两套地图用同一批坐标和过滤规则，分别模拟机器人及能步行和游泳的生物。

summary.csv 按地图统计到达终点多边形的数量。changes.csv 记录变化坐标。ok 表示完整路径，partial 表示未到终点，off 表示起点或终点附近没有可用多边形，error 表示查询失败。测试没有覆盖实时障碍物、仇恨、动态门、服务器脚本或游戏内跟随。

在验证目录中把 Classic 的 x64_Release 加入 PATH 后，可用下列命令对同一组机器人路线比较 1024、2048、4096 个节点的查询。ns 只计 Detour 的 findPath 耗时，单次耗时受机器负载影响。内存只统计节点池和优先队列。主对照测试保留 512 个多边形的缓冲区。按当前 PlayerBots 短路径的默认上限复核时，统计 bot 为 ok 且 polys 不超过 74 的记录。

```powershell
.\ClassicCheck.exe $Candidate routes.txt budget.csv --budget
```
