@echo off
rem Compile every game's revision of AtariG1.qpf, one after the other.
rem Run from src\fpga with Quartus's bin64 folder on the PATH, e.g.
rem   set PATH=C:\intelFPGA_lite\18.1\quartus\bin64;%PATH%
rem Bitstreams: output_files\AtariG1_Hydra.rbf, output_files\AtariG1_PitFight.rbf
cd /d "%~dp0"
for %%r in (AtariG1_Hydra AtariG1_PitFight) do (
    echo ==== %%r ====
    quartus_sh --flow compile AtariG1 -c %%r || exit /b 1
)
echo All revisions compiled.
