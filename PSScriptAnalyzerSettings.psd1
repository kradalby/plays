@{
    IncludeRules = @('*')
    Rules = @{
        # The laptop runs Windows PowerShell 5.1. Its newest bundled profile is
        # Windows 10 1809.
        PSUseCompatibleSyntax = @{
            Enable = $true
            TargetVersions = @('5.1')
        }
        PSUseCompatibleCommands = @{
            Enable = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseCompatibleTypes = @{
            Enable = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseConsistentIndentation = @{
            Enable = $true
        }
        PSPlaceOpenBrace = @{
            Enable = $true
        }
        PSUseCorrectCasing = @{
            Enable = $true
        }
        PSAvoidSemicolonsAsLineTerminators = @{
            Enable = $true
        }
    }
}
