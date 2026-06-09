@ECHO off
SETLOCAL ENABLEDELAYEDEXPANSION

SET "PYTHON_SCRIPT=%~dp0fastq_search.py"

IF "%~1"=="" GOTO :missing_arg
IF "%~2"=="" GOTO :missing_arg
IF "%~3"=="" GOTO :missing_arg

SET "INPUT_PATH=%~1"
SET "SEARCH_SEQ=%~2"
SET "OUTPUT_DIR=%~3"
SET "THREADS=%~4"
IF "%THREADS%"=="" SET "THREADS=1"

IF NOT EXIST "%OUTPUT_DIR%\" (
    MKDIR "%OUTPUT_DIR%"
    IF ERRORLEVEL 1 (
        ECHO ERROR: Could not create output directory: %OUTPUT_DIR%
        EXIT /B 1
    )
)

SET "LOG_FILE=%OUTPUT_DIR%\pipeline.log"
TYPE NUL > "%LOG_FILE%"

CALL :log INFO "Pipeline Started"
CALL :log INFO "Input: %INPUT_PATH%"
CALL :log INFO "Search Sequence: %SEARCH_SEQ%"
CALL :log INFO "Output Directory: %OUTPUT_DIR%"
CALL :log INFO "Threads: %THREADS%"

IF NOT EXIST "%INPUT_PATH%" (
    CALL :log ERROR "Input path not found: %INPUT_PATH%"
    EXIT /B 1
)

IF NOT EXIST "%PYTHON_SCRIPT%" (
    CALL :log ERROR "Python script not found: %PYTHON_SCRIPT%"
    EXIT /B 1
)

IF EXIST "%INPUT_PATH%\" (
    SET "FOUND_FASTQ=0"
    FOR %%F IN ("%INPUT_PATH%\*.fastq.gz") DO (
        IF EXIST "%%~fF" (
            SET "FOUND_FASTQ=1"
            CALL :check_gzip "%%~fF"
            IF ERRORLEVEL 1 EXIT /B 1
        )
    )
    IF "!FOUND_FASTQ!"=="0" (
        CALL :log ERROR "No .fastq.gz files found in directory: %INPUT_PATH%"
        EXIT /B 1
    )
) ELSE (
    CALL :check_gzip "%INPUT_PATH%"
    IF ERRORLEVEL 1 EXIT /B 1
)

CALL :log INFO "GZIP compression verified"
CALL :log INFO "Launching fastq_search.py"

python "%PYTHON_SCRIPT%" ^
    --input "%INPUT_PATH%" ^
    --search "%SEARCH_SEQ%" ^
    --output "%OUTPUT_DIR%" ^
    --threads "%THREADS%" ^
    >> "%LOG_FILE%" 2>&1

SET "EXIT_CODE=%ERRORLEVEL%"
IF NOT "%EXIT_CODE%"=="0" (
    CALL :log ERROR "Python execution failed with exit code %EXIT_CODE%"
    EXIT /B %EXIT_CODE%
)

CALL :log INFO "Pipeline Finished Successfully"
EXIT /B 0

:missing_arg
ECHO Usage: %~nx0 ^<input.fastq.gz^|input_dir^> ^<search_sequence^> ^<output_dir^> [threads]
ECHO Example: %~nx0 input\ ATCTAGTA output\ 4
EXIT /B 1

:check_gzip
SET "_FILE=%~1"
FOR /F "delims=" %%M IN ('powershell -NoProfile -Command "$fs = [System.IO.File]::OpenRead('%_FILE%'); $b0 = $fs.ReadByte(); $b1 = $fs.ReadByte(); $fs.Close(); ('{0:X2}{1:X2}' -f $b0, $b1).ToUpper()"') DO SET "_MAGIC=%%M"
IF NOT "!_MAGIC!"=="1F8B" (
    CALL :log ERROR "File is not gzip compressed: %_FILE%"
    EXIT /B 1
)
EXIT /B 0

:log
SET "_LVL=%~1"
SET "_MSG=%~2"
FOR /F "delims=" %%T IN ('powershell -NoProfile -Command "Get-Date -Format 'yyyy-MM-dd HH:mm:ss'"') DO SET "_TS=%%T"
SET "_ENTRY=%_TS% %_LVL% %_MSG%"
ECHO !_ENTRY!
ECHO !_ENTRY! >> "%LOG_FILE%"
EXIT /B 0
