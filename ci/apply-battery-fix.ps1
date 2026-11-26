# Applies the "Battery Lifetime = NaN" fix (driver BatteryEstimatedTime / Capacity÷Rate fallback)
# to PowerMonPlugin 1.3.7.5 sources. Byte-preserving (Latin-1 round trip) because
# BatteryInfoHandler.h is GBK-encoded. Throws if any anchor is missing, so CI fails loudly.
param([string]$Root = (Join-Path $PSScriptRoot '..'))
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::Latin1

function Update-SourceFile([string]$rel, [object[]]$pairs) {
    $f = Join-Path $Root $rel
    $t = [System.IO.File]::ReadAllText($f, $enc)
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    for ($k = 0; $k -lt $pairs.Count; $k += 2) {
        $old = ([string]$pairs[$k]).Replace("`r`n", "`n").Replace("`n", $nl)
        $new = ([string]$pairs[$k + 1]).Replace("`r`n", "`n").Replace("`n", $nl)
        $i = $t.IndexOf($old)
        if ($i -lt 0 -or $t.IndexOf($old, $i + 1) -ge 0) { throw "$rel : anchor not found or not unique:`n$old" }
        $t = $t.Substring(0, $i) + $new + $t.Substring($i + $old.Length)
    }
    [System.IO.File]::WriteAllText($f, $t, $enc)
    "patched $rel"
}

Update-SourceFile 'PowerMonPlugin/BatteryInfoHandler.h' @(
"	bool is_relative_battery_rate = false;
",
"	bool is_relative_battery_rate = false;

	// Fallback remaining-time estimate (seconds, -1 = unknown). Used when
	// GetSystemPowerStatus() reports BatteryLifeTime = BATTERY_LIFE_UNKNOWN,
	// which is the case on e.g. Surface Laptop (Snapdragon / ARM64).
	INT64 _est_seconds = -1;
	double _est_ewma = -1.0;
",
"	INT64 GetBatteryLifeTime() const {",
"	INT64 GetEstimatedRemainingSeconds() const {
		return _est_seconds;
	}

	// Called after every successful IOCTL_BATTERY_QUERY_STATUS.
	// 1) ask the battery driver for BatteryEstimatedTime (AtRate = 0 -> current rate);
	// 2) otherwise derive Capacity(mWh) / -Rate(mW).
	// The result is smoothed (EWMA, ~30 samples) so the taskbar value is stable.
	void UpdateEstimatedTime() {
		INT64 raw = -1;
		const bool discharging = (_qry_result_info.PowerState & BATTERY_DISCHARGING) != 0;
		if (discharging && _h_Battery != INVALID_HANDLE_VALUE) {
			BATTERY_QUERY_INFORMATION bqi = { 0 };
			bqi.BatteryTag = _qry_bws_inf.BatteryTag;
			bqi.InformationLevel = BatteryEstimatedTime;
			bqi.AtRate = 0;
			ULONG est = BATTERY_UNKNOWN_TIME;
			DWORD dwOut = 0;
			if (DeviceIoControl(_h_Battery, IOCTL_BATTERY_QUERY_INFORMATION,
				&bqi, sizeof(bqi), &est, sizeof(est), &dwOut, NULL)
				&& dwOut == sizeof(est) && est != BATTERY_UNKNOWN_TIME && est > 0) {
				raw = (INT64)est;
			}
			else if (!is_relative_battery_rate
				&& _qry_result_info.Rate != (LONG)BATTERY_UNKNOWN_RATE
				&& _qry_result_info.Rate < 0
				&& _qry_result_info.Capacity != BATTERY_UNKNOWN_CAPACITY
				&& _qry_result_info.Capacity > 0) {
				raw = (INT64)((double)_qry_result_info.Capacity * 3600.0
					/ (double)(-(INT64)_qry_result_info.Rate));
			}
		}
		if (raw < 0) {
			_est_ewma = -1.0;
			_est_seconds = -1;
			return;
		}
		_est_ewma = (_est_ewma < 0) ? (double)raw : _est_ewma + ((double)raw - _est_ewma) / 30.0;
		_est_seconds = (INT64)(_est_ewma + 0.5);
	}

	INT64 GetBatteryLifeTime() const {",
"				&dwOut,
				NULL)) {

				return 0;
			}
			else {
				DWORD err_code = GetLastError();",
"				&dwOut,
				NULL)) {

				UpdateEstimatedTime();
				return 0;
			}
			else {
				_est_ewma = -1.0;
				_est_seconds = -1;
				DWORD err_code = GetLastError();"
)

Update-SourceFile 'PowerMonPlugin/BatteryPowerMonItem.cpp' @(
"			case 0:
			{
				if (_lpBatteryInfoHandler->GetBatteryLifeTime() == -1) {
					swprintf_s(out_val_text, _lpFormatHandler->GetNaNString());
				}
				else {
					_lpFormatHandler->FormatTimerStringFromSeconds(out_val_text, PrintValueStrBufferSize,
						_lpBatteryInfoHandler->GetBatteryLifeTime());
				}

			}break;",
"			case 0:
			{
				// Prefer Windows' own estimate; if Windows reports it as unknown
				// (BatteryLifeTime == 0xFFFFFFFF), use the battery driver's
				// BatteryEstimatedTime or Capacity / Rate instead of showing NaN.
				INT64 secs = _lpBatteryInfoHandler->GetBatteryLifeTime();
				if (secs < 0) {
					secs = _lpBatteryInfoHandler->GetEstimatedRemainingSeconds();
				}
				if (secs < 0) {
					swprintf_s(out_val_text, _lpFormatHandler->GetNaNString());
				}
				else {
					_lpFormatHandler->FormatTimerStringFromSeconds(out_val_text, PrintValueStrBufferSize, secs);
				}

			}break;",
"			}break;


			}
		}
		else {

			swprintf_s(out_val_text, _lpFormatHandler->GetNaNString());
		}",
"			}break;


			}
		}
		else if (_lpBatteryInfoHandler->GetACLineStatus() == 0
			&& _lpBatteryInfoHandler->GetEstimatedRemainingSeconds() >= 0) {
			// Battery opened but not flagged as a system battery by
			// BatteryInformation: still show the driver-derived estimate.
			_lpFormatHandler->FormatTimerStringFromSeconds(out_val_text, PrintValueStrBufferSize,
				_lpBatteryInfoHandler->GetEstimatedRemainingSeconds());
		}
		else {

			swprintf_s(out_val_text, _lpFormatHandler->GetNaNString());
		}"
)

Update-SourceFile 'PowerMonPlugin/PowerMon.rc' @(
" FILEVERSION 1,3,7,5", " FILEVERSION 1,3,7,6",
" PRODUCTVERSION 1,3,7,5", " PRODUCTVERSION 1,3,7,6",
'VALUE "FileVersion", "1.3.7.5"', 'VALUE "FileVersion", "1.3.7.6"',
'VALUE "ProductVersion", "1.3.7.5"', 'VALUE "ProductVersion", "1.3.7.6"'
)
