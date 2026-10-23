@{
    RootModule = 'ELECTRO.Core.psm1'
    ModuleVersion = '0.0.1'
    GUID = '35f426b3-798f-4cb8-bc77-7aec52f73b5d'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "Core tools for ELECTRO's environment"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @()
    FunctionsToExport = @('Get-UserConfirmation', 'Get-UserInput', 'Write-LogOutput', 'Write-LogError', 'Get-Out', 'df', 'du', 'Start-CustomClear', 'Start-Removing', 'hostname', 'Restart-Session', 'Test-Environment', 'Test-All')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
