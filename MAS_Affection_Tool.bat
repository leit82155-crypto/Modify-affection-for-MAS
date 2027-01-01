@echo off
setlocal
title MAS 好感度修改工具
echo ============================================================
echo   MAS 好感度修改工具（纯存档数据 / 不重置 / 可自定义）
echo   - 不向游戏目录新增任何文件，自动清除残留的 Affection1200 子模组
echo   - 当前值、好感度备份列表、Ren'Py 滚动备份同步为目标值，永不回退
echo   - 之后游戏内正常互动加减与存档照常保留，不再被重置
echo ============================================================
echo.
set "GAME_DIR=%~1"
set "TARGET=%~2"
:ask_dir
if not defined GAME_DIR (
    set /p "GAME_DIR=请输入游戏目录（例如 A:\新建文件夹\monika）: "
)
if not defined GAME_DIR (
    echo 未输入游戏目录，已退出。
    pause
    exit /b 1
)
set "GAME_DIR=%GAME_DIR:"=%"
if not exist "%GAME_DIR%\game\" (
    echo [错误] 该目录下找不到 game 文件夹，请重新输入。
    set "GAME_DIR="
    goto ask_dir
)
if not defined TARGET (
    set /p "TARGET=请输入目标好感度（直接回车默认 1200）: "
)
if not defined TARGET set "TARGET=1200"
set "MAS_GAME_DIR=%GAME_DIR%"
set "MAS_TARGET=%TARGET%"
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText('%~f0',[Text.Encoding]::GetEncoding(936));$i=$t.LastIndexOf('#__PS_BEGIN__');if($i -lt 0){Write-Host 'EMBED SCRIPT NOT FOUND';exit 1};Invoke-Expression $t.Substring($i+13)"
if errorlevel 1 (
    echo.
    echo [失败] 修改未完成，请查看上方错误信息。
) else (
    echo.
)
pause
exit /b 0
#__PS_BEGIN__
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}

$gameDir = $env:MAS_GAME_DIR
$targetStr = $env:MAS_TARGET
if ([string]::IsNullOrWhiteSpace($gameDir)) { Write-Host '[错误] 未提供游戏目录。'; exit 1 }
if ([string]::IsNullOrWhiteSpace($targetStr)) { $targetStr = '1200' }

$gameDir = $gameDir.Trim().Trim('"')
if (-not (Test-Path -LiteralPath (Join-Path $gameDir 'game'))) {
    Write-Host ("[错误] 游戏目录无效（找不到 game 文件夹）: " + $gameDir); exit 1
}

$target = 0.0
$okNum = [double]::TryParse($targetStr.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$target)
if (-not $okNum -or [double]::IsNaN($target) -or [double]::IsInfinity($target) -or $target -lt -100000 -or $target -gt 10000000) {
    Write-Host ("[错误] 好感度必须是数字（-100000 ~ 10000000）: " + $targetStr); exit 1
}

$proc = Get-Process -Name DDLC -ErrorAction SilentlyContinue
if ($proc) { Write-Host '[错误] 检测到游戏正在运行（DDLC.exe），请先完全退出游戏后再操作。'; exit 1 }

# 定位 persistent
$p = $env:MAS_PERSISTENT
if ([string]::IsNullOrWhiteSpace($p)) {
    $cand = Join-Path $env:APPDATA 'RenPy\Monika After Story\persistent'
    if (Test-Path -LiteralPath $cand) {
        $p = $cand
    } else {
        $found = @(Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'RenPy') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'persistent' } | Where-Object { Test-Path -LiteralPath $_ })
        if ($found.Count -eq 1) { $p = $found[0] }
        elseif ($found.Count -gt 1) {
            Write-Host '[错误] 找到多个存档目录，无法确定 persistent，请检查:'
            $found | ForEach-Object { Write-Host ("  " + $_) }
            exit 1
        } else {
            Write-Host '[错误] 未找到 persistent 存档，请先启动一次游戏生成存档后再运行本工具。'; exit 1
        }
    }
}
if (-not (Test-Path -LiteralPath $p)) { Write-Host ("[错误] 找不到 persistent: " + $p); exit 1 }

# 清理此前可能新增的子模组文件（不触碰其他模组和本体文件）
$subDir = Join-Path $gameDir 'game\Submods\Affection1200'
$subRel = @('game\Submods\Affection1200\affection_1200.rpy', 'game\Submods\Affection1200\affection_1200.rpyc')
foreach ($rel in $subRel) {
    $full = Join-Path $gameDir $rel
    if (Test-Path -LiteralPath $full) { Remove-Item -LiteralPath $full -Force; Write-Host ("已删除残留子模组文件: " + $rel) }
}
if (Test-Path -LiteralPath $subDir) {
    $left = @(Get-ChildItem -LiteralPath $subDir -Force -ErrorAction SilentlyContinue)
    if ($left.Count -eq 0) { Remove-Item -LiteralPath $subDir -Force; Write-Host '已删除空子模组目录: game\Submods\Affection1200' }
    else { Write-Host ("[提示] 目录中仍有其他文件，未删除: " + $subDir) }
}

Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;
using System.Globalization;
using System.Collections.Generic;

public static class MasAffTool
{
    static byte[] Inflate(byte[] z)
    {
        using (MemoryStream ms = new MemoryStream(z, 2, z.Length - 6))
        using (DeflateStream ds = new DeflateStream(ms, CompressionMode.Decompress))
        using (MemoryStream outMs = new MemoryStream())
        {
            byte[] buf = new byte[8192];
            int n;
            while ((n = ds.Read(buf, 0, buf.Length)) > 0) outMs.Write(buf, 0, n);
            return outMs.ToArray();
        }
    }

    static byte[] DeflateZlib(byte[] raw)
    {
        byte[] deflated;
        using (MemoryStream ms = new MemoryStream())
        {
            ms.WriteByte(0x78); ms.WriteByte(0x9C);
            using (DeflateStream ds = new DeflateStream(ms, CompressionLevel.Optimal, true))
            {
                ds.Write(raw, 0, raw.Length);
            }
            deflated = ms.ToArray();
        }
        uint a = 1, b = 0;
        for (int i = 0; i < raw.Length; i++)
        {
            a = (a + raw[i]) % 65521;
            b = (b + a) % 65521;
        }
        uint adler = (b << 16) | a;
        byte[] result = new byte[deflated.Length + 4];
        Buffer.BlockCopy(deflated, 0, result, 0, deflated.Length);
        int o = deflated.Length;
        result[o] = (byte)(adler >> 24);
        result[o + 1] = (byte)(adler >> 16);
        result[o + 2] = (byte)(adler >> 8);
        result[o + 3] = (byte)(adler);
        return result;
    }

    static bool TryParseAff(string s, out double[] vals)
    {
        vals = null;
        if (s.Length != 152) return false;
        byte[] hexBytes;
        try { hexBytes = Convert.FromBase64String(s); } catch { return false; }
        if (hexBytes.Length != 112) return false;
        char[] chars = new char[112];
        for (int i = 0; i < 112; i++)
        {
            int c = hexBytes[i];
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
            chars[i] = (char)c;
        }
        string hex = new string(chars);
        byte[] data = new byte[56];
        for (int i = 0; i < 56; i++) data[i] = Convert.ToByte(hex.Substring(i * 2, 2), 16);
        double[] v = new double[7];
        for (int i = 0; i < 7; i++)
        {
            byte[] tmp = new byte[8];
            Buffer.BlockCopy(data, i * 8, tmp, 0, 8);
            Array.Reverse(tmp);
            v[i] = BitConverter.ToDouble(tmp, 0);
            if (double.IsNaN(v[i]) || double.IsInfinity(v[i])) return false;
        }
        if (v[0] < -100000.0 || v[0] > 100000000.0) return false;
        vals = v;
        return true;
    }

    static string EncodeAff(double[] oldVals, double target)
    {
        double[] v = (double[])oldVals.Clone();
        v[0] = target;
        byte[] data = new byte[56];
        for (int i = 0; i < 7; i++)
        {
            byte[] tmp = BitConverter.GetBytes(v[i]);
            Array.Reverse(tmp);
            Buffer.BlockCopy(tmp, 0, data, i * 8, 8);
        }
        StringBuilder hex = new StringBuilder(112);
        for (int i = 0; i < 56; i++) hex.Append(data[i].ToString("x2"));
        return Convert.ToBase64String(Encoding.ASCII.GetBytes(hex.ToString()));
    }

    static void AtomicWrite(string path, byte[] bytes)
    {
        string tmp = path + ".masaff.tmp";
        File.WriteAllBytes(tmp, bytes);
        try
        {
            if (File.Exists(path)) File.Replace(tmp, path, null);
            else File.Move(tmp, path);
        }
        catch
        {
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }
    }

    public static string Process(string persistentPath, double target)
    {
        byte[] raw = Inflate(File.ReadAllBytes(persistentPath));
        Encoding latin1 = Encoding.GetEncoding(28591);
        string text = latin1.GetString(raw);

        Regex rx = new Regex("[A-Za-z0-9+/]{150}==", RegexOptions.Compiled);
        List<string> uniq = new List<string>();
        foreach (Match m in rx.Matches(text))
        {
            if (uniq.Contains(m.Value)) continue;
            double[] v;
            if (TryParseAff(m.Value, out v)) uniq.Add(m.Value);
        }
        if (uniq.Count == 0) throw new Exception("persistent 中未找到好感度编码数据");

        double oldAff = 0;
        int curKeyPos = text.IndexOf("_mas_affection_data", StringComparison.Ordinal);
        if (curKeyPos >= 0)
        {
            Match curM = rx.Match(text, curKeyPos);
            if (curM.Success)
            {
                double[] cv;
                if (TryParseAff(curM.Value, out cv)) oldAff = cv[0];
            }
        }
        int totalRepl = 0;
        foreach (string old in uniq)
        {
            double[] v;
            TryParseAff(old, out v);
            string nw = EncodeAff(v, target);
            if (nw == old) continue;
            int occ = 0, idx = 0;
            while ((idx = text.IndexOf(old, idx, StringComparison.Ordinal)) >= 0) { occ++; idx += old.Length; }
            text = text.Replace(old, nw);
            totalRepl += occ;
        }

        byte[] newCompressed = DeflateZlib(latin1.GetBytes(text));
        string checkText = latin1.GetString(Inflate(newCompressed));
        int candCount = 0, okCount = 0;
        foreach (Match m in rx.Matches(checkText))
        {
            double[] v;
            if (TryParseAff(m.Value, out v))
            {
                candCount++;
                if (Math.Abs(v[0] - target) < 1e-9) okCount++;
            }
        }
        if (candCount == 0 || candCount != okCount)
            throw new Exception("写回校验失败: 候选 " + candCount + " 个，仅 " + okCount + " 个等于目标值");

        AtomicWrite(persistentPath, newCompressed);

        string dir = Path.GetDirectoryName(persistentPath);
        string[] baks = Directory.GetFiles(dir, "persistent*.bak");
        int rb = 0;
        foreach (string b in baks)
        {
            AtomicWrite(b, newCompressed);
            rb++;
        }

        return string.Format(CultureInfo.InvariantCulture,
            "old={0:0.######}; new={1:0.######}; unique={2}; occ={3}; cand={4}; rolling={5}",
            oldAff, target, uniq.Count, totalRepl, candCount, rb);
    }
}
"@

Write-Host ''
Write-Host '正在写入存档...'
$res = [MasAffTool]::Process($p, $target)
Write-Host ("存档位置: " + $p)
Write-Host ("处理结果: " + $res)
Write-Host ''
Write-Host ''
Write-Host '===== 完成 ====='
Write-Host ('好感度已设为 ' + $target.ToString('0.######', [System.Globalization.CultureInfo]::InvariantCulture))
Write-Host "当前好感度、全部好感度备份条目、Ren'Py 滚动备份均已同步为该值，不会回退。"
Write-Host '未向游戏目录新增任何文件；游戏内互动加减与存档仍按原版逻辑生效，之后增减会正常保留。'
