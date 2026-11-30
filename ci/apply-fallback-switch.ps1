# Adds the enable_battery_time_fallback switch (default off) on top of the
# Battery Lifetime fallback commit (PR #45). Encoding-preserving: UTF-8 files keep
# their BOM/no-BOM state, BatteryInfoHandler.h (GBK) is edited as raw bytes.
# Throws if any anchor is missing or ambiguous.
param([string]$Root = (Join-Path $PSScriptRoot '..'))
$ErrorActionPreference = 'Stop'

function Update-SourceFile([string]$rel, [object[]]$pairs) {
    $f = Join-Path $Root $rel
    $bytes = [System.IO.File]::ReadAllBytes($f)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    try { $null = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes); $isUtf8 = $true } catch { $isUtf8 = $false }
    $enc = if ($isUtf8) { [System.Text.UTF8Encoding]::new($hasBom) } else { [System.Text.Encoding]::Latin1 }
    $t = $enc.GetString($bytes)
    if ($hasBom) { $t = $t.Substring(1) }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    for ($k = 0; $k -lt $pairs.Count; $k += 2) {
        $old = ([string]$pairs[$k]).Replace("`r`n", "`n").Replace("`n", $nl)
        $new = ([string]$pairs[$k + 1]).Replace("`r`n", "`n").Replace("`n", $nl)
        $i = $t.IndexOf($old)
        if ($i -lt 0 -or $t.IndexOf($old, $i + 1) -ge 0) { throw "$rel : anchor not found or not unique:`n$old" }
        $t = $t.Substring(0, $i) + $new + $t.Substring($i + $old.Length)
    }
    $out = $enc.GetBytes($t)
    if ($hasBom) { $out = [byte[]](0xEF, 0xBB, 0xBF) + $out }
    [System.IO.File]::WriteAllBytes($f, $out)
    "patched $rel ($(if ($isUtf8) { 'UTF-8' } else { 'legacy bytes' }), BOM=$hasBom)"
}

# --- setting ---------------------------------------------------------------
Update-SourceFile 'PowerMonPlugin/DataManager.h' @(
"	bool keep_last_valid_value = false;
",
"	bool keep_last_valid_value = false;
	// Battery Lifetime: when Windows reports the remaining time as unknown,
	// fall back to the battery driver's estimate. Off by default.
	bool enable_battery_time_fallback = false;
",
"		this->keep_last_valid_value = other.keep_last_valid_value;
",
"		this->keep_last_valid_value = other.keep_last_valid_value;
		this->enable_battery_time_fallback = other.enable_battery_time_fallback;
"
)

Update-SourceFile 'PowerMonPlugin/DataManager.cpp' @(
"		m_setting_data.keep_last_valid_value =
			(GetPrivateProfileInt(L`"config`", L`"keep_last_valid_value`",
				0, m_config_path.c_str()) != 0);
",
"		m_setting_data.keep_last_valid_value =
			(GetPrivateProfileInt(L`"config`", L`"keep_last_valid_value`",
				0, m_config_path.c_str()) != 0);

		m_setting_data.enable_battery_time_fallback =
			(GetPrivateProfileInt(L`"config`", L`"enable_battery_time_fallback`",
				0, m_config_path.c_str()) != 0);
",
"		WritePrivateProfileInt(L`"config`", L`"keep_last_valid_value`",
			(int)(m_setting_data.keep_last_valid_value), m_config_path.c_str());
",
"		WritePrivateProfileInt(L`"config`", L`"keep_last_valid_value`",
			(int)(m_setting_data.keep_last_valid_value), m_config_path.c_str());
		WritePrivateProfileInt(L`"config`", L`"enable_battery_time_fallback`",
			(int)(m_setting_data.enable_battery_time_fallback), m_config_path.c_str());
"
)

# --- options page checkbox ---------------------------------------------------
Update-SourceFile 'PowerMonPlugin/resource.h' @(
"#define IDC_CHECK_KEEP_LAST_VALUE       1037
",
"#define IDC_CHECK_KEEP_LAST_VALUE       1037
#define IDC_CHECK_BATTERY_TIME_FALLBACK 1038
",
"#define _APS_NEXT_CONTROL_VALUE         1038",
"#define _APS_NEXT_CONTROL_VALUE         1039"
)

Update-SourceFile 'PowerMonPlugin/PowerMon.rc' @(
'    CONTROL         "Keep Last Valid Value",IDC_CHECK_KEEP_LAST_VALUE,"Button",BS_AUTOCHECKBOX | WS_TABSTOP,15,51,100,10
',
'    CONTROL         "Keep Last Valid Value",IDC_CHECK_KEEP_LAST_VALUE,"Button",BS_AUTOCHECKBOX | WS_TABSTOP,15,51,100,10
    CONTROL         "Battery Time Fallback",IDC_CHECK_BATTERY_TIME_FALLBACK,"Button",BS_AUTOCHECKBOX | WS_TABSTOP,116,51,96,10
'
)

Update-SourceFile 'PowerMonPlugin/OptionsDlg.cpp' @(
"	hw_sensor_page.CheckDlgButton(IDC_CHECK_KEEP_LAST_VALUE, m_data.keep_last_valid_value);
",
"	hw_sensor_page.CheckDlgButton(IDC_CHECK_KEEP_LAST_VALUE, m_data.keep_last_valid_value);
	hw_sensor_page.CheckDlgButton(IDC_CHECK_BATTERY_TIME_FALLBACK, m_data.enable_battery_time_fallback);
",
"	m_data.keep_last_valid_value =
		(hw_sensor_page.IsDlgButtonChecked(IDC_CHECK_KEEP_LAST_VALUE) != 0);
",
"	m_data.keep_last_valid_value =
		(hw_sensor_page.IsDlgButtonChecked(IDC_CHECK_KEEP_LAST_VALUE) != 0);
	m_data.enable_battery_time_fallback =
		(hw_sensor_page.IsDlgButtonChecked(IDC_CHECK_BATTERY_TIME_FALLBACK) != 0);
"
)

# --- gate: no extra IOCTL and no estimate while the switch is off -------------
Update-SourceFile 'PowerMonPlugin/BatteryInfoHandler.h' @(
"	INT64 _est_seconds = -1;
	double _est_ewma = -1.0;
",
"	INT64 _est_seconds = -1;
	double _est_ewma = -1.0;

public:
	// Mirrors SettingData::enable_battery_time_fallback; set before each update.
	bool enable_estimate_fallback = false;

protected:
",
"		INT64 raw = -1;
		const bool discharging = (_qry_result_info.PowerState & BATTERY_DISCHARGING) != 0;
		if (discharging && _h_Battery != INVALID_HANDLE_VALUE) {",
"		INT64 raw = -1;
		const bool discharging = (_qry_result_info.PowerState & BATTERY_DISCHARGING) != 0;
		if (enable_estimate_fallback && discharging && _h_Battery != INVALID_HANDLE_VALUE) {"
)

Update-SourceFile 'PowerMonPlugin/PowerMon.cpp' @(
"	int updateBatteryInfoResult = _bih.UpdateBatteryInfo();",
"	_bih.enable_estimate_fallback = g_data.m_setting_data.enable_battery_time_fallback;
	int updateBatteryInfoResult = _bih.UpdateBatteryInfo();"
)

# --- docs ----------------------------------------------------------------------
Update-SourceFile 'README.md' @(
"### Enabling CPU/GPU Monitoring
",
"### Battery Time Fallback

| Key | Default | Description |
| --- | --- | --- |
| ``enable_battery_time_fallback`` | ``0`` | ``1`` = when Windows reports the remaining battery time as unknown, show the battery driver's estimate instead of NaN |

Some devices (e.g. Surface Laptop on Snapdragon / ARM64) report the remaining time from ``GetSystemPowerStatus()`` as unknown even while discharging, so **Battery Lifetime** always shows NaN. With this option on, PowerMon asks the battery driver for its own estimate (``BatteryEstimatedTime``) and, if that is unavailable, uses remaining capacity / discharge rate, lightly smoothed. Windows' value is still preferred whenever it exists, and NaN is still shown on AC power or when no estimate is available. The option can also be toggled with **Battery Time Fallback** on the hardware monitor page of the options dialog.

### Enabling CPU/GPU Monitoring
"
)

Update-SourceFile 'README.zh.md' @(
"| Keep Last Valid Value | 关闭 | 关闭 = 无效读数显示 NaN 占位符；开启 = 保留并显示最后一次有效读数 |
",
"| Keep Last Valid Value | 关闭 | 关闭 = 无效读数显示 NaN 占位符；开启 = 保留并显示最后一次有效读数 |
| Battery Time Fallback | 关闭 | 开启后，当 Windows 报告电池剩余时间未知时，Battery Lifetime 改用电池驱动的估算值；仍无估算时显示 NaN |
",
"keep_last_valid_value=0       ; 0=无效读数显示 NaN；1=保留上次有效值
",
"keep_last_valid_value=0       ; 0=无效读数显示 NaN；1=保留上次有效值

; === 电池剩余时间回退 ===
enable_battery_time_fallback=0 ; 1=Windows 报告剩余时间未知时，改用电池驱动估算值（默认关闭）
"
)
