# Modify-affection-for-MAS
# MAS 好感度修改工具

给 Monika After Story（0.12.x）改好感度的小 bat，双击就能用。

不改游戏本体，也不装 mod，直接改存档。改完之后正常聊天、互动加减好感都照常算，存档也照常保存，下次启动不会变回去。

## 用法

1. 关掉游戏
2. 双击 `MAS_Affection_Tool.bat`
3. 输入游戏目录，比如 `A:\新建文件夹\monika`（也可以直接把游戏文件夹拖到 bat 上）
4. 输入想要的好感度，直接回车就是 1200

## 它改了什么

改的是 `%APPDATA%\RenPy\Monika After Story\persistent` 里的好感度，还有里面的好感备份和同目录下的 `persistent*.bak`，全部一起同步成新值，所以不会被旧备份盖回去。

游戏目录里如果留着之前加的 `game\Submods\Affection1200`，会被顺手删掉，其它 mod 不动。

## 注意

- 只支持 Windows，用的是系统自带的 PowerShell（Win10/11 默认有）
- 用之前先把游戏退了
- 只适配 MAS 0.12.x 的存档格式，其它版本没试过
- 改之前最好自己备份一下 `persistent`

bat 里就是批处理加 PowerShell，没加壳没加密，可以自己打开看。
