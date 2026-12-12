param(
    [string]$VivadoBin = 'F:/Xilinx/Vivado/2020.2/bin',
    [string]$OutputDirectory = "$env:TEMP/riscv-axi-ddr-tests"
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$rtl = "$repo/system/system.srcs/sources_1/new"
$sim = "$repo/system/system.srcs/sim_1/new"
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
foreach ($top in @('tb_axi_bridge', 'tb_ddr_video', 'tb_ddr_multiframe', 'tb_ddr_cache', 'tb_cache_cpu', 'tb_cached_fetch_cancel', 'tb_cpu_core')) {
    $dir = Join-Path $OutputDirectory $top
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Push-Location $dir
    try {
        Set-Content -LiteralPath run.tcl -Encoding ASCII -Value "run all`nquit"
        $files = @(if ($top -eq 'tb_axi_bridge') {
            @("$rtl/local_to_axi.v", "$rtl/axi_to_local.v", "$rtl/soc_axi_bridge.v")
        } elseif ($top -in @('tb_ddr_video', 'tb_ddr_multiframe')) {
            @("$rtl/ddr_video.v")
        } elseif ($top -eq 'tb_ddr_cache') {
            @("$rtl/ddr_line_cache.v", "$rtl/cache_axi_master.v", "$rtl/ddr_cache.v", "$sim/cache_test_memory.sv")
        } elseif ($top -eq 'tb_cached_fetch_cancel') {
            @("$rtl/cached_fetch_port.v")
        } else {
            Get-ChildItem -LiteralPath $rtl -Filter '*.v' | ForEach-Object { $_.FullName }
            if ($top -eq 'tb_cache_cpu') { "$sim/cache_test_memory.sv" }
        })
        & "$VivadoBin/xvlog.bat" --sv --include $rtl @files "$sim/$top.sv" *> compile.log
        if ($LASTEXITCODE -ne 0) { throw "See $dir/compile.log" }
        & "$VivadoBin/xelab.bat" $top -s test_sim --timescale 1ns/1ps *> elaborate.log
        if ($LASTEXITCODE -ne 0) { throw "See $dir/elaborate.log" }
        & "$VivadoBin/xsim.bat" test_sim -tclbatch run.tcl *> run.log
        if ($LASTEXITCODE -ne 0 -or !(Select-String -LiteralPath run.log -SimpleMatch 'RESULT: PASS' -Quiet)) {
            throw "See $dir/run.log"
        }
        Select-String -LiteralPath run.log -Pattern 'Checks:|RESULT:' | ForEach-Object { $_.Line }
    } finally { Pop-Location }
}
